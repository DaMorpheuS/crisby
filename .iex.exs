import IEx.Helpers

alias Cribzy.Zigbee.IExHelpers, as: Zigbee

IO.puts("""
Zigbee IEx helpers loaded.

  Zigbee.diag()          — full diagnostic dump
  Zigbee.watch()         — print join events live
  Zigbee.permit_join(60) — open network for pairing
  Zigbee.devices()       — list paired devices
  Zigbee.snapshot()      — quick status map
""")
