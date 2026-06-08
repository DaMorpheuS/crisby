defmodule Cribzy.Zigbee.IExHelpers do
  @moduledoc """
  Convenience helpers for driving and debugging the Zigbee stack from IEx.

      iex -S mix phx.server

      Zigbee.diag()
      Zigbee.watch()
      Zigbee.permit_join(120)
      Zigbee.devices()
  """

  alias Cribzy.Home.Devices
  alias Cribzy.Zigbee.{Config, Coordinator, Registry}
  alias Cribzy.Zigbee.ASH.Connection
  alias Cribzy.Zigbee.EZSP.Session

  @pubsub Cribzy.PubSub
  @topic "zigbee:events"
  @watcher :zigbee_iex_watcher

  @doc "Print a full diagnostic snapshot."
  def diag do
    IO.puts("\n=== Zigbee diagnostics ===\n")

    print_row("enabled", Config.enabled?())
    print_row("mock", Config.mock?())
    print_row("trace", Config.trace?())
    print_row("serial", Config.serial_port() || "(auto-detect failed)")
    print_row("baud", Config.baud_rate())

    IO.puts("\n-- processes --")
    print_process("Coordinator", Coordinator)
    print_process("Connection", Connection)
    print_process("Session", Session)
    print_process("Registry", Registry)
    print_process("SerialPort", Cribzy.Zigbee.SerialPort)
    print_process("MockTransport", Cribzy.Zigbee.MockTransport)

    IO.puts("\n-- connection --")
    print_row("ash status", safe(&Connection.status/0))
    print_row("registry", safe(&Registry.get_status/0))

    network = safe(fn -> Devices.get_active_network() end, nil)
    IO.puts("\n-- network --")

    print_row(
      "db network",
      case network do
        %{id: _} = n -> %{id: n.id, pan_id: n.pan_id, channel: n.channel}
        _ -> network
      end
    )

    devices = safe(fn -> Devices.list_devices() end, [])
    IO.puts("\n-- devices (#{length(devices)}) --")
    Enum.each(devices, &print_device/1)

    IO.puts("\n-- recent events --")
    Enum.each(safe(fn -> Devices.list_recent_events(5) end, []), &print_event/1)

    IO.puts("\n-- watcher --")
    print_row("active", watcher_running?())

    IO.puts("")
    :ok
  end

  @doc "Return coordinator status map (same as the dashboard)."
  def status, do: Coordinator.status()

  @doc "List persisted devices."
  def devices, do: Devices.list_devices()

  @doc "List recent events."
  def events(limit \\ 10), do: Devices.list_recent_events(limit)

  @doc "Open the network for pairing. Default: configured seconds (usually 60)."
  def permit_join(seconds \\ Config.permit_join_default_seconds()) do
    case Coordinator.permit_join(seconds) do
      {:ok, until} ->
        IO.puts("[zigbee] permit join ON for #{seconds}s (until #{format_dt(until)})")
        IO.puts("[zigbee] put your device in pairing mode now")
        {:ok, until}

      {:error, reason} ->
        IO.puts("[zigbee] permit join FAILED: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc "Re-run coordinator bootstrap."
  def bootstrap(opts \\ []) do
    IO.puts("[zigbee] bootstrapping with #{inspect(opts)}...")
    result = Coordinator.bootstrap(opts)
    IO.inspect(result, label: "[zigbee] bootstrap")
    result
  end

  @doc """
  Subscribe to join/device events and print them to the console.

  Run `Zigbee.permit_join()` in another command or the same session after starting watch.
  """
  def watch do
    stop_watch()

    parent = self()

    pid =
      spawn_link(fn ->
        Phoenix.PubSub.subscribe(@pubsub, @topic)
        send(parent, {:zigbee_watch_started, self()})

        receive_loop()
      end)

    receive do
      {:zigbee_watch_started, ^pid} ->
        Process.register(pid, @watcher)
        IO.puts("\n=== Zigbee watch started ===")
        IO.puts("Listening on #{@topic}. Call Zigbee.stop_watch/0 to stop.\n")
        {:ok, pid}
    end
  end

  @doc "Stop the background event watcher started by `watch/0`."
  def stop_watch do
    case Process.whereis(@watcher) do
      nil ->
        :ok

      pid ->
        Process.unregister(@watcher)
        Process.exit(pid, :normal)
        IO.puts("[zigbee] watch stopped")
        :ok
    end
  end

  @doc "Print EZSP + registry info in one glance."
  def snapshot do
    %{
      ash: safe(&Connection.status/0),
      registry: safe(&Registry.get_status/0),
      devices: safe(fn -> length(Devices.list_devices()) end, 0),
      events: safe(fn -> length(Devices.list_recent_events(20)) end, 0)
    }
  end

  defp receive_loop do
    receive do
      {:zigbee_event, event} ->
        print_live_event(event)
        receive_loop()

      {:device_joined, device} ->
        IO.puts(
          "[zigbee watch] DEVICE JOINED ieee=#{Devices.format_ieee(device.ieee_address)} nwk=0x#{Integer.to_string(device.nwk_address || 0, 16)}"
        )

        receive_loop()
    end
  end

  defp print_live_event(%{type: type} = event) do
    ieee =
      event
      |> Map.get(:ieee_address)
      |> format_ieee_optional()

    nwk = Map.get(event, :nwk_address)

    IO.puts(
      "[zigbee watch] #{type} ieee=#{ieee} nwk=#{format_nwk(nwk)} status=#{Map.get(event, :status, "-")}"
    )
  end

  defp print_live_event(other) do
    IO.inspect(other, label: "[zigbee watch]")
  end

  defp print_device(device) do
    IO.puts(
      "  #{Devices.format_ieee(device.ieee_address)}  nwk=#{format_nwk(device.nwk_address)}  last_seen=#{format_dt(device.last_seen_at)}"
    )
  end

  defp print_event(event) do
    IO.puts("  #{format_dt(event.inserted_at)}  #{event.event_type}  #{inspect(event.payload)}")
  end

  defp print_row(label, value) do
    IO.puts("  #{String.pad_trailing(label <> ":", 14)} #{inspect(value)}")
  end

  defp print_process(label, module) do
    case Process.whereis(module) do
      nil -> IO.puts("  #{label}: not running")
      pid -> IO.puts("  #{label}: #{inspect(pid)}")
    end
  end

  defp watcher_running?, do: Process.whereis(@watcher) != nil

  defp safe(fun, default \\ :error) do
    fun.()
  rescue
    _ -> default
  catch
    :exit, _ -> default
  end

  defp format_ieee_optional(nil), do: "-"
  defp format_ieee_optional(ieee), do: Devices.format_ieee(ieee)

  defp format_nwk(nil), do: "-"
  defp format_nwk(nwk), do: "0x#{Integer.to_string(nwk, 16)}"

  defp format_dt(nil), do: "-"

  defp format_dt(%DateTime{} = dt) do
    Calendar.strftime(dt, "%H:%M:%S")
  end
end
