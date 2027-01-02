# Run from the repository root with mix check.domain. Uses the installed OTP tools.
# Mix prunes OTP tools from the application path. Keep them out of the production release.
for app <- [:dialyzer, :syntax_tools], not Code.ensure_loaded?(app) do
  [dir] = Path.wildcard(Path.join([to_string(:code.root_dir()), "lib", "#{app}-*", "ebin"]))
  true = Code.append_path(dir)
end

defmodule Loom.DomainCheck do
  @moduledoc false
  @values ~w(Skiff Mass CargoHold Delivery FuelTank MailRun Payload Vehicle Pump Directive Refueling Radio Ring RingLine OldTown RingProduction TrussDispatch TrussTraffic TrussBeds MagnetWorks YardPacket RimDrone Tender Tanker FuelNet)
  @library [
    Kernel,
    Access,
    String.Chars,
    :lists,
    ArgumentError,
    Enum,
    List,
    Map,
    MapSet,
    String,
    Integer,
    Float,
    :elixir_erl_pass
  ]
  @bifs ~w(is_integer is_map_key ++ -- length byte_size map_size binary_to_integer not ceil * + - / >= > < =< == /= =/= =:= div error element map_get integer_to_binary get_module_info max min rem round abs)a

  def run do
    beams = Enum.flat_map(@values, &module_files/1)

    for path <- beams do
      {:ok, {caller, [imports: imports]}} = :beam_lib.chunks(path, [:imports])

      for {m, f, arity} <- imports, not allowed?(m, f) do
        Mix.raise(
          "#{inspect(caller)} calls #{inspect(m)}.#{f}/#{arity} outside the decision layer. Pass in the observation or review the dependency."
        )
      end
    end

    # Persist only the standard library lookup table. Always analyze the current domain code.
    cache =
      Path.join(
        Mix.Project.build_path(),
        "domain-v1-#{System.otp_release()}-#{:erlang.system_info(:version)}-#{System.version()}.plt"
      )

    plt = String.to_charlist(cache)

    unless File.exists?(cache) do
      Mix.shell().info("Building the OTP and Elixir type database")

      [] =
        :dialyzer.run(
          analysis_type: :plt_build,
          # This table indexes only the listed libraries. Their optional external
          # dependencies (e.g. the IEx shell) are outside the table. No Loom code is in it.
          warnings: [:no_unknown],
          apps: [:erts, :kernel, :stdlib, :elixir],
          output_plt: plt
        )
    end

    warnings =
      :dialyzer.run(
        analysis_type: :succ_typings,
        init_plt: plt,
        files: beams,
        warnings: [:error_handling, :unmatched_returns, :unknown]
      )

    for warning <- warnings,
        do: Mix.shell().error(:dialyzer.format_warning(warning) |> IO.chardata_to_string())

    if warnings != [], do: Mix.raise("Dialyzer found #{length(warnings)} domain warnings")
    Mix.shell().info("Checked imports and types for #{length(beams)} domain modules")
  end

  defp module_files(name) do
    base = Path.join(Mix.Project.compile_path(), "Elixir.Loom.#{name}")
    unless File.regular?(base <> ".beam"), do: Mix.raise("Missing domain module Loom.#{name}")
    Enum.map([base <> ".beam" | Path.wildcard(base <> ".*.beam")], &String.to_charlist/1)
  end

  # Direct compiled calls only. This is a design check, not a sandbox.
  defp allowed?(Range, :new), do: true
  defp allowed?(Function, :identity), do: true
  defp allowed?(:erlang, f), do: f in @bifs
  defp allowed?(:maps, f) when f in [:remove, :from_list, :values, :keys], do: true
  defp allowed?(Enum, f) when f in [:random, :shuffle, :take_random], do: false
  defp allowed?(m, _) when m in @library, do: true

  defp allowed?(m, _) do
    case String.split(Atom.to_string(m), ".") do
      ["Elixir", "Loom", name | _] -> name in @values
      _ -> false
    end
  end
end

Loom.DomainCheck.run()
