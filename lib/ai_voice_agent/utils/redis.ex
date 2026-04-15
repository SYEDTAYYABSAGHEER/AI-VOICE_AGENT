defmodule AiVoiceAgent.RedisPool do
  @moduledoc "Supervised Redis connection pool using Redix."

  def child_spec(_opts) do
    config = Application.get_env(:ai_voice_agent, :redis, [])
    url = config[:url] || "redis://localhost:6379"
    pool_size = config[:pool_size] || 10

    children =
      for i <- 1..pool_size do
        Supervisor.child_spec(
          {Redix, {url, [name: :"redix_#{i}"]}},
          id: {Redix, i}
        )
      end

    %{
      id: __MODULE__,
      type: :supervisor,
      start: {Supervisor, :start_link, [children, [strategy: :one_for_one]]}
    }
  end

  def command(command) do
    pool_size = Application.get_env(:ai_voice_agent, :redis, [])[:pool_size] || 10
    connection = :"redix_#{:rand.uniform(pool_size)}"
    Redix.command(connection, command)
  end

  def set(key, value, ttl \\ nil) do
    if ttl do
      command(["SET", key, value, "EX", ttl])
    else
      command(["SET", key, value])
    end
  end

  def get(key) do
    command(["GET", key])
  end

  def del(key) do
    command(["DEL", key])
  end

  def incr(key) do
    command(["INCR", key])
  end

  def lpush(key, value) do
    command(["LPUSH", key, value])
  end

  def lrange(key, start, stop) do
    command(["LRANGE", key, start, stop])
  end
end

defmodule AiVoiceAgent.Calls.ConversationStore do
  @moduledoc """
  Stores active conversation state in Redis for fast access.
  Used as a backup to the in-memory CallSession GenServer.
  """
  use GenServer

  def start_link(_), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  @impl true
  def init(_), do: {:ok, %{}}

  def save_context(call_id, messages) do
    json = Jason.encode!(messages)
    AiVoiceAgent.RedisPool.set("conv:#{call_id}", json, 3600)
  end

  def load_context(call_id) do
    case AiVoiceAgent.RedisPool.get("conv:#{call_id}") do
      {:ok, nil} -> []
      {:ok, json} -> Jason.decode!(json)
      _ -> []
    end
  end

  def clear_context(call_id) do
    AiVoiceAgent.RedisPool.del("conv:#{call_id}")
  end
end
