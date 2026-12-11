#
# This file is part of Edgehog.
#
# Copyright 2026 SECO Mind Srl
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
# SPDX-License-Identifier: Apache-2.0
#

defmodule Edgehog.Secrets.Client do
  @moduledoc """
  Client for OpenBao/Vault.
  """

  alias Edgehog.Config

  @doc """
  Executes an HTTP request to Vault.
  """
  def request(method, url_path, body \\ "", headers \\ [], options \\ []) do
    {headers, options} = populate_vault_headers(headers, options)
    vault_url = Config.vault_url!()

    {params, req_extra_opts} = Keyword.pop(options, :params, [])
    req_extra_opts = Keyword.drop(req_extra_opts, [:token, :namespace])

    req_opts =
      [
        method: method,
        base_url: vault_url,
        url: url_path,
        headers: headers,
        params: params,
        max_retries: 1
      ]
      |> Keyword.merge(req_extra_opts)
      |> maybe_put_body(body)

    Req.request(req_opts)
  end

  @doc """
  Adds custom headers for OpenBao/Vault calls.
  """
  def populate_vault_headers(headers, opts) do
    {token, opts} = Keyword.pop(opts, :token, Config.vault_token!())
    {namespace, opts} = Keyword.pop(opts, :namespace)
    headers = headers |> add_token_to_header(token) |> add_namespace_to_header(namespace)
    {headers, opts}
  end

  defp add_token_to_header(headers, token) do
    [{"X-Vault-Token", token} | headers]
  end

  defp add_namespace_to_header(headers, namespace) do
    case namespace do
      nil -> headers
      namespace -> [{"X-Vault-Namespace", namespace} | headers]
    end
  end

  defp maybe_put_body(req_opts, body) when body in ["", nil], do: req_opts
  defp maybe_put_body(req_opts, body), do: Keyword.put(req_opts, :body, body)

  @doc """
  Issues a GET request to the given url_path.
  """
  def get(url_path, headers \\ [], options \\ []) do
    request(:get, url_path, "", headers, options)
  end

  @doc """
  Issues a POST request to the given url_path.
  """
  def post(url_path, body \\ "", headers \\ [], options \\ []) do
    request(:post, url_path, body, headers, options)
  end

  @doc """
  Issues a DELETE request to the given url_path.
  """
  def delete(url_path, headers \\ [], options \\ []) do
    request(:delete, url_path, "", headers, options)
  end

  @doc """
  Issues a LIST request to the given url_path.

  Returns `{:ok, response}` if the request is successful, `{:error, reason}`
  otherwise.
  """
  def list(url_path, headers \\ [], options \\ []) do
    list_opts = [params: [list: "true"]]
    options = Keyword.merge(options, list_opts, fn :params, v1, v2 -> Keyword.merge(v1, v2) end)
    get(url_path, headers, options)
  end
end
