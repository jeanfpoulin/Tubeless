defmodule Pinchflat.Plex.HTTPClient do
  @moduledoc """
  `:httpc`-backed implementation of `Pinchflat.Plex.Client`.

  Asks Plex for JSON (`Accept: application/json`) so no XML parsing is needed. The
  token is sent in the `X-Plex-Token` header and is never put in a URL or logged.
  """

  @behaviour Pinchflat.Plex.Client

  @timeout_ms 30_000

  @impl Pinchflat.Plex.Client
  def request(method, base_url, path, params, token) do
    url = String.to_charlist(base_url <> path <> query_string(params))
    headers = [{~c"X-Plex-Token", String.to_charlist(token)}, {~c"Accept", ~c"application/json"}]

    request =
      if method in [:get, :delete],
        do: {url, headers},
        else: {url, headers, ~c"application/x-www-form-urlencoded", ~c""}

    case :httpc.request(method, request, [timeout: @timeout_ms, connect_timeout: 10_000], body_format: :binary) do
      {:ok, {{_, status, _}, _headers, body}} when status in 200..299 ->
        decode(body)

      {:ok, {{_, status, reason}, _headers, _body}} ->
        {:error, "Plex returned HTTP #{status} #{reason}"}

      {:error, reason} ->
        {:error, "could not reach Plex: #{inspect(reason)}"}
    end
  end

  defp query_string([]), do: ""
  defp query_string(params), do: "?" <> URI.encode_query(params)

  defp decode(""), do: {:ok, %{}}

  defp decode(body) do
    case Jason.decode(body) do
      {:ok, map} when is_map(map) -> {:ok, map}
      _ -> {:error, "Plex returned an unexpected response"}
    end
  end
end
