defmodule Pinchflat.Plex.Client do
  @moduledoc """
  Behaviour for the HTTP requests Tubeless makes to a Plex server.

  The real implementation is `Pinchflat.Plex.HTTPClient`. Tests swap in a Mox mock
  through the `:plex_client` application env, the same way other external
  dependencies are injected in this project.
  """

  @type method :: :get | :post | :put | :delete

  @doc """
  Sends one request to the Plex server and returns the decoded JSON body.

  Returns {:ok, map()} | {:error, String.t()}
  """
  @callback request(method(), base_url :: String.t(), path :: String.t(), params :: keyword(), token :: String.t()) ::
              {:ok, map()} | {:error, String.t()}

  @doc "The configured client module."
  def impl, do: Application.get_env(:pinchflat, :plex_client, Pinchflat.Plex.HTTPClient)
end
