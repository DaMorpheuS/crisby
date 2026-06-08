defmodule CribzyWeb.Zigbee.DashboardLive do
  use CribzyWeb, :live_view

  alias Cribzy.Home.Devices
  alias Cribzy.Zigbee.{Config, Coordinator}
  alias Cribzy.Zigbee.EZSP.Types

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Cribzy.PubSub, "zigbee:events")
    end

    {:ok, load_dashboard(socket)}
  end

  @impl true
  def handle_event("permit_join", _params, socket) do
    seconds = Config.permit_join_default_seconds()

    case Coordinator.permit_join(seconds) do
      {:ok, until} ->
        {:noreply,
         socket
         |> put_flash(:info, "Permit join enabled for #{seconds} seconds")
         |> assign(:permit_join_until, until)
         |> refresh_status()}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Permit join failed: #{inspect(reason)}")}
    end
  end

  def handle_event("bootstrap_fresh", _params, socket) do
    case Coordinator.bootstrap(mode: :fresh, auto: false) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Fresh Zigbee network formed")
         |> refresh_status()}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Bootstrap failed: #{inspect(reason)}")}
    end
  end

  def handle_event("restore_backup", %{"backup" => %{"json" => json}}, socket) do
    case Coordinator.restore_backup(json) do
      {:ok, _network} ->
        {:noreply,
         socket
         |> put_flash(:info, "Coordinator backup restored")
         |> refresh_status()}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, "Restore failed: #{inspect(reason)}")}
    end
  end

  def handle_event("restore_backup", _params, socket) do
    {:noreply, put_flash(socket, :error, "Please paste a coordinator backup JSON file")}
  end

  @impl true
  def handle_info({:zigbee_event, event}, socket) do
    Devices.record_event(event.type, Map.drop(event, [:type]))
    {:noreply, refresh_status(socket)}
  end

  def handle_info({:device_joined, _device}, socket) do
    {:noreply, refresh_status(socket)}
  end

  def handle_info(:tick, socket) do
    if socket.assigns.permit_join_until &&
         DateTime.compare(DateTime.utc_now(), socket.assigns.permit_join_until) != :lt do
      {:noreply, assign(socket, :permit_join_until, nil)}
    else
      Process.send_after(self(), :tick, 1_000)
      {:noreply, socket}
    end
  end

  defp load_dashboard(socket) do
    socket
    |> refresh_status()
    |> assign(:permit_join_until, nil)
    |> then(fn s ->
      Process.send_after(self(), :tick, 1_000)
      s
    end)
  end

  defp refresh_status(socket) do
    status = Coordinator.status()

    assign(socket,
      registry: status.registry,
      devices: status.devices,
      events: status.events,
      mock?: Config.mock?(),
      serial_port: Config.serial_port(),
      baud_rate: Config.baud_rate()
    )
  end

  def format_connection(:connected), do: "Connected"
  def format_connection(:connecting), do: "Connecting..."
  def format_connection(:disconnected), do: "Disconnected"
  def format_connection({:error, reason}), do: "Error: #{inspect(reason)}"
  def format_connection(other), do: to_string(other)

  def format_ieee(nil), do: "—"
  def format_ieee(ieee), do: Types.eui64_to_string(ieee)

  def format_datetime(nil), do: "—"

  def format_datetime(%DateTime{} = dt) do
    Calendar.strftime(dt, "%Y-%m-%d %H:%M:%S UTC")
  end

  def permit_join_active?(nil), do: false

  def permit_join_active?(until) do
    DateTime.compare(DateTime.utc_now(), until) == :lt
  end

  def permit_join_remaining(nil), do: 0

  def permit_join_remaining(until) do
    max(DateTime.diff(until, DateTime.utc_now(), :second), 0)
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <section class="rounded-xl border border-zinc-200 bg-white p-6 shadow-sm">
      <h2 class="text-lg font-semibold text-zinc-900">{@title}</h2>
      <div class="mt-4">{render_slot(@inner_block)}</div>
    </section>
    """
  end
end
