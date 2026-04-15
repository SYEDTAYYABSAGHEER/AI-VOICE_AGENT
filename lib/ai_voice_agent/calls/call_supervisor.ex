defmodule AiVoiceAgent.Calls.CallSupervisor do
  @moduledoc """
  DynamicSupervisor that spawns a CallServer for every active call.
  Uses a Registry for named process lookup by call_id.
  """
  use DynamicSupervisor
  require Logger

  def start_link(_opts) do
    DynamicSupervisor.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @impl true
  def init(:ok) do
    # Also start the Registry here
    Registry.start_link(keys: :unique, name: AiVoiceAgent.CallRegistry)
    DynamicSupervisor.init(strategy: :one_for_one, max_children: 500)
  end

  def start_call(call_id) do
    spec = {AiVoiceAgent.Calls.CallServer, call_id}
    case DynamicSupervisor.start_child(__MODULE__, spec) do
      {:ok, pid} ->
        Logger.info("Started CallServer pid=#{inspect(pid)} for call=#{call_id}")
        {:ok, pid}
      {:error, {:already_started, pid}} ->
        {:ok, pid}
      error ->
        Logger.error("Failed to start CallServer for call=#{call_id}: #{inspect(error)}")
        error
    end
  end

  def stop_call(call_id) do
    case Registry.lookup(AiVoiceAgent.CallRegistry, call_id) do
      [{pid, _}] ->
        DynamicSupervisor.terminate_child(__MODULE__, pid)
      [] ->
        :ok
    end
  end

  def active_call_count do
    DynamicSupervisor.count_children(__MODULE__).active
  end

  def active_calls do
    Registry.select(AiVoiceAgent.CallRegistry, [{{:"$1", :_, :_}, [], [:"$1"]}])
  end
end
