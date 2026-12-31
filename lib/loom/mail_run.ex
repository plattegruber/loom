defmodule Loom.MailRun do
  @moduledoc "A live flight waits for contact. Only the forecast schedules a route deadline."
  defstruct phase: :on_route, due_at: nil
  @type t :: %__MODULE__{phase: :on_route, due_at: integer() | nil}
end
