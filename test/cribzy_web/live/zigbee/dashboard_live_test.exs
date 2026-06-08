defmodule CribzyWeb.Zigbee.DashboardLiveTest do
  use CribzyWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  test "renders zigbee dashboard", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/zigbee")
    assert html =~ "Zigbee Dashboard"
    assert html =~ "Coordinator"
  end
end
