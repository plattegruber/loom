defmodule Loom.FlightPort do
  @moduledoc "Private Fly WireGuard ingress to the loopback-only ActorSync listener."
  use Task, restart: :permanent
  def start_link(opts), do: Task.start_link(fn -> listen(opts) end)

  defp listen(opts) do
    {:ok, ip} = :inet.getaddr(~c"fly-local-6pn", :inet6)

    {:ok, s} =
      :gen_tcp.listen(Keyword.get(opts, :private, 14472), [
        :inet6,
        :binary,
        ip: ip,
        active: false,
        reuseaddr: true,
        nodelay: true
      ])

    accept(s, Keyword.get(opts, :host, 14471))
  end

  defp accept(s, port) do
    {:ok, peer} = :gen_tcp.accept(s)

    {:ok, pid} =
      Task.start(fn ->
        receive do
          :go ->
            {:ok, local} =
              :gen_tcp.connect(
                {127, 0, 0, 1},
                port,
                [:binary, active: false, nodelay: true],
                3000
              )

            :ok = :inet.setopts(peer, active: :once)
            :ok = :inet.setopts(local, active: :once)
            pump(peer, local)
        after
          3000 -> :ok
        end
      end)

    if :gen_tcp.controlling_process(peer, pid) == :ok, do: send(pid, :go)
    accept(s, port)
  end

  defp pump(a, b) do
    receive do
      {:tcp, s, bytes} ->
        other = if s == a, do: b, else: a

        with :ok <- :gen_tcp.send(other, bytes),
             :ok <- :inet.setopts(s, active: :once),
             do: pump(a, b)

      _ ->
        :ok
    after
      30000 -> :ok
    end
  end
end
