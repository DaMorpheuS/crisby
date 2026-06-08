defmodule Cribzy.Repo do
  use Ecto.Repo,
    otp_app: :cribzy,
    adapter: Ecto.Adapters.Postgres
end
