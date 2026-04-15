defmodule AiVoiceAgent.Utils.Logger do
  require Logger

  def info(msg, meta \\ []), do: Logger.info(msg, meta)
  def error(msg, meta \\ []), do: Logger.error(msg, meta)
  def warning(msg, meta \\ []), do: Logger.warning(msg, meta)
  def debug(msg, meta \\ []), do: Logger.debug(msg, meta)
end

defmodule AiVoiceAgent.Utils.Database do
  def connectDB do
    # Connection handled by Ecto Repo
    :ok
  end
end
