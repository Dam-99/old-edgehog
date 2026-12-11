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

defmodule Edgehog.Secrets.Core do
  @moduledoc """
  Core functionality for OpenBao/Vault Transit and Namespace operations.
  """

  alias Edgehog.Config
  alias Edgehog.Secrets.Client

  require Logger

  # OpenBao marks a namespace as tainted while creation is in progress and
  # refuses concurrent creation requests for the same namespace, so concurrent
  # creations of a shared parent require retrying until creation completes
  @namespace_retry_attempts 10
  @namespace_retry_interval_ms 100

  @doc """
  Returns the namespace tokens for the tenant KEK: `["edgehog_encrypted_data_kek", tenant_slug]`
  """
  @spec tenant_kek_namespace_tokens(String.t()) :: [String.t()]
  def tenant_kek_namespace_tokens(tenant_slug) do
    ["edgehog_encrypted_data_kek", tenant_slug]
  end

  @doc """
  Returns the final namespace path from a list of tokens, prefixed with the base namespace.
  """
  @spec tokens_to_namespace([String.t()]) :: String.t()
  def tokens_to_namespace(namespace_tokens) do
    base_namespace = Config.vault_base_namespace!()
    Path.join([base_namespace | namespace_tokens])
  end

  @doc """
  Hierarchically creates nested namespaces from tokens.
  """
  @spec create_nested_namespace([String.t()]) :: {:ok, String.t()} | {:error, term()}
  def create_nested_namespace(namespace_tokens) do
    init_namespace = Config.vault_base_namespace!()

    Enum.reduce_while(namespace_tokens, {:ok, init_namespace}, fn new_namespace,
                                                                  {:ok, base_namespace} ->
      case ensure_namespace_created(base_namespace, new_namespace) do
        :ok ->
          new_base_namespace = Path.join(base_namespace, new_namespace)
          {:cont, {:ok, new_base_namespace}}

        {:error, error} ->
          Logger.error(
            "Error creating new namespace #{new_namespace} on #{base_namespace}: #{format_error(error)}"
          )

          {:halt, {:error, :namespace_creation_error}}
      end
    end)
  end

  defp ensure_namespace_created(
         base_namespace,
         new_namespace,
         attempts_left \\ @namespace_retry_attempts
       ) do
    # check if namespace already exists; if not, attempt to create it
    headers = []
    options = [namespace: base_namespace]

    case Client.get("/v1/sys/namespaces/#{new_namespace}", headers, options) do
      {:ok, %Req.Response{status: 200, body: body}} = response ->
        case parse_data_key(body, "tainted") do
          {:ok, false} ->
            :ok

          {:ok, true} ->
            retry(
              &ensure_namespace_created(base_namespace, new_namespace, &1),
              attempts_left,
              response
            )

          error ->
            error
        end

      {:ok, %Req.Response{status: 404}} ->
        create_namespace(base_namespace, new_namespace, attempts_left)

      error ->
        {:error, error}
    end
  end

  # Extracts a specific key from the 'data' map in a JSON response.
  @spec parse_data_key(String.t() | map(), String.t()) :: {:ok, term()} | {:error, term()}
  defp parse_data_key(body, key) do
    with {:ok, data} <- parse_json_data(body),
         {:ok, value} <- Map.fetch(data, key) do
      {:ok, value}
    else
      _ -> {:error, {:data_key_not_found, key}}
    end
  end

  # Extracts the 'data' field from a JSON response body (map or binary).
  @spec parse_json_data(String.t() | map()) :: {:ok, map()} | {:error, term()}
  defp parse_json_data(json_str) when is_binary(json_str) do
    case Jason.decode(json_str) do
      {:ok, map} -> parse_json_data(map)
      _ -> {:error, {:invalid_response_body, json_str}}
    end
  end

  defp parse_json_data(%{"data" => data}) when is_map(data), do: {:ok, data}
  defp parse_json_data(body), do: {:error, {:invalid_response_body, body}}

  defp create_namespace(base_namespace, new_namespace, attempts_left) do
    headers = []
    options = [namespace: base_namespace]

    case Client.post("/v1/sys/namespaces/#{new_namespace}", "", headers, options) do
      {:ok, %Req.Response{status: 200}} ->
        :ok

      {:ok, %Req.Response{status: 400}} = error ->
        retry(&create_namespace(base_namespace, new_namespace, &1), attempts_left, error)

      error ->
        {:error, error}
    end
  end

  defp retry(retry_fun, attempts_left, error) do
    if attempts_left > 1 do
      Process.sleep(@namespace_retry_interval_ms)
      retry_fun.(attempts_left - 1)
    else
      {:error, error}
    end
  end

  @spec format_error(term()) :: String.t()
  def format_error({:ok, %Req.Response{status: status, body: body}}),
    do: "status #{status}, body: #{inspect(body)}"

  def format_error({:error, {:invalid_response_body, _body}}), do: "invalid response body"
  def format_error(other), do: inspect(other)

  @doc """
  Mounts Transit Secrets Engine in the given namespace.
  Tolerates 'already in use at transit' for idempotence.
  """
  @spec mount_transit_engine(String.t()) :: :ok | :error
  def mount_transit_engine(namespace) do
    req_body = Jason.encode!(%{type: "transit"})
    headers = [{"Content-Type", "application/json"}]
    options = [{:namespace, namespace}]

    case Client.post("/v1/sys/mounts/transit", req_body, headers, options) do
      {:ok, %Req.Response{status: status}} when status in [200, 204] ->
        :ok

      {:ok, %Req.Response{status: 400, body: body}} = resp ->
        if (is_binary(body) and body =~ "already in use at transit") or
             (is_map(body) and inspect(body) =~ "already in use at transit") do
          :ok
        else
          Logger.error(
            "Encountered error while mounting Transit Secrets Engine in namespace #{namespace}: #{format_error(resp)}"
          )

          :error
        end

      error_resp ->
        Logger.error(
          "Encountered error while mounting Transit Secrets Engine in namespace #{namespace}: #{format_error(error_resp)}"
        )

        :error
    end
  end

  @doc """
  Creates a KEK of type "aes256-gcm96" in the Transit Secrets Engine.
  """
  @spec create_kek(String.t(), boolean(), boolean(), String.t()) :: :ok | :error
  def create_kek(key_name, allow_key_export, allow_plaintext_backup, namespace) do
    req_body =
      Jason.encode!(%{
        type: "aes256-gcm96",
        exportable: allow_key_export,
        allow_plaintext_backup: allow_plaintext_backup
      })

    headers = [{"Content-Type", "application/json"}]
    options = [{:namespace, namespace}]

    case Client.post("/v1/transit/keys/#{key_name}", req_body, headers, options) do
      {:ok, %Req.Response{status: status}} when status in [200, 204] ->
        Logger.warning("Created key #{key_name} in namespace #{namespace}")
        :ok

      error_resp ->
        Logger.error(
          "Encountered error while creating key #{key_name}: #{format_error(error_resp)}"
        )

        :error
    end
  end

  @doc """
  Lists keys in Transit Secrets Engine.
  """
  @spec list_keys(String.t()) :: {:ok, [String.t()]} | :error
  def list_keys(namespace) do
    headers = [{"Content-Type", "application/json"}]
    options = [{:namespace, namespace}]

    case Client.list("/v1/transit/keys", headers, options) do
      {:ok, %{status: 200, body: resp_body}} ->
        case parse_data_key(resp_body, "keys") do
          {:ok, keys} ->
            filter_real_keys(keys)

          {:error, reason} ->
            Logger.error("Encountered error while getting keys list: #{inspect(reason)}")
            :error
        end

      {:ok, %{status: 404}} ->
        {:ok, []}

      error_resp ->
        Logger.error("Encountered error while getting keys list: #{format_error(error_resp)}")

        :error
    end
  end

  defp filter_real_keys(keys) do
    # drop the "import/" element that (if present) is listed as a key
    # but is actually an operational endpoint
    keys = Enum.reject(keys, fn key -> key == "import/" end)
    {:ok, keys}
  end

  @doc """
  Generates a new Data Encryption Key (DEK) wrapped under the named transit key (KEK).

  Returns `{:ok, %{plaintext: binary(), ciphertext: String.t()}}` where:
  - `plaintext` — raw DEK bytes
  - `ciphertext` — vault-formatted wrapped DEK
  """
  @spec generate_dek(String.t(), String.t(), keyword()) ::
          {:ok, %{plaintext: binary(), ciphertext: String.t()}} | :error
  def generate_dek(kek_key_name, namespace, opts \\ []) do
    bits = Keyword.get(opts, :bits, 256)
    headers = [{"Content-Type", "application/json"}]
    options = [namespace: namespace] ++ Keyword.take(opts, [:token])

    with {:ok, %{status: 200, body: body}} <-
           Client.post(
             "/v1/transit/datakey/plaintext/#{kek_key_name}",
             Jason.encode!(%{bits: bits}),
             headers,
             options
           ),
         {:ok, data} <- parse_json_data(body),
         {:ok, plaintext} <- decode_base64_field(data, "plaintext"),
         {:ok, ciphertext} <- Map.fetch(data, "ciphertext") do
      {:ok, %{plaintext: plaintext, ciphertext: ciphertext}}
    else
      error ->
        Logger.error(
          "Failed to generate DEK with key #{kek_key_name} in namespace #{namespace}: #{format_error(error)}"
        )

        :error
    end
  end

  defp decode_base64_field(data, field) do
    with {:ok, b64} <- Map.fetch(data, field),
         {:ok, decoded} <- Base.decode64(b64) do
      {:ok, decoded}
    else
      _ -> :error
    end
  end

  @doc """
  Unwraps a DEK ciphertext using the named transit key (KEK).
  """
  @spec unwrap_dek(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, binary()} | :error
  def unwrap_dek(kek_key_name, ciphertext, namespace, opts \\ []) do
    headers = [{"Content-Type", "application/json"}]
    options = [namespace: namespace] ++ Keyword.take(opts, [:token])

    with {:ok, %{status: 200, body: body}} <-
           Client.post(
             "/v1/transit/decrypt/#{kek_key_name}",
             Jason.encode!(%{ciphertext: ciphertext}),
             headers,
             options
           ),
         {:ok, data} <- parse_json_data(body),
         plaintext_b64 when is_binary(plaintext_b64) <- Map.get(data, "plaintext"),
         {:ok, plaintext} <- Base.decode64(plaintext_b64) do
      {:ok, plaintext}
    else
      reason ->
        Logger.error(
          "Failed to unwrap DEK with key #{kek_key_name} in namespace #{namespace}: #{format_error(reason)}"
        )

        :error
    end
  end

  @doc """
  Encrypts `plaintext` using AES-256-GCM with the provided plaintext DEK.
  Returns `{:ok, blob}` where `blob` is `iv <> tag <> ciphertext`.

  The 12-byte IV and 16-byte authentication tag are prepended to the ciphertext
  so decryption only requires the single blob and the DEK.
  """
  @spec encrypt_with_dek(binary(), binary()) :: {:ok, binary()}
  def encrypt_with_dek(plaintext, dek) do
    iv = :crypto.strong_rand_bytes(12)

    {ciphertext, tag} =
      :crypto.crypto_one_time_aead(:aes_256_gcm, dek, iv, plaintext, <<>>, true)

    {:ok, iv <> tag <> ciphertext}
  end

  @doc """
  Decrypts a blob produced by `encrypt_with_dek/2`.

  Expects `blob` to be `iv (12 bytes) <> tag (16 bytes) <> ciphertext`.
  Returns `{:ok, plaintext}` on success or `:error` if authentication fails.
  """
  @spec decrypt_with_dek(binary(), binary()) :: {:ok, binary()} | :error
  def decrypt_with_dek(<<iv::binary-12, tag::binary-16, ciphertext::binary>>, dek) do
    case :crypto.crypto_one_time_aead(:aes_256_gcm, dek, iv, ciphertext, <<>>, tag, false) do
      :error ->
        Logger.warning("AES-256-GCM decryption failed: authentication tag mismatch")
        :error

      plaintext when is_binary(plaintext) ->
        {:ok, plaintext}
    end
  end

  @doc """
  Encrypts plaintext using OpenBao Transit Secrets Engine with the given key.
  """
  @spec encrypt(String.t(), binary(), list()) :: {:ok, String.t()} | :error
  def encrypt(key_name, plaintext, options) do
    req_body = Jason.encode!(%{plaintext: Base.encode64(plaintext)})
    headers = [{"Content-Type", "application/json"}]

    case Client.post("/v1/transit/encrypt/#{key_name}", req_body, headers, options) do
      {:ok, %{status: 200, body: body}} ->
        with {:ok, data} <- parse_json_data(body),
             ciphertext when is_binary(ciphertext) <- Map.get(data, "ciphertext") do
          {:ok, ciphertext}
        else
          _ -> :error
        end

      error_resp ->
        Logger.error(
          "Encountered error while encrypting with key #{key_name}: #{format_error(error_resp)}"
        )

        :error
    end
  end

  @doc """
  Decrypts a vault ciphertext using OpenBao Transit Secrets Engine with the given key.
  """
  @spec decrypt(String.t(), String.t(), list()) :: {:ok, binary()} | :error
  def decrypt(key_name, ciphertext, options) do
    req_body = Jason.encode!(%{ciphertext: ciphertext})
    headers = [{"Content-Type", "application/json"}]

    case Client.post("/v1/transit/decrypt/#{key_name}", req_body, headers, options) do
      {:ok, %{status: 200, body: body}} ->
        with {:ok, data} <- parse_json_data(body),
             plaintext_b64 when is_binary(plaintext_b64) <- Map.get(data, "plaintext"),
             {:ok, plaintext} <- Base.decode64(plaintext_b64) do
          {:ok, plaintext}
        else
          _ -> :error
        end

      error_resp ->
        Logger.error(
          "Encountered error while decrypting with key #{key_name}: #{format_error(error_resp)}"
        )

        :error
    end
  end

  @doc """
  Rotates the key with the given name in the given namespace.
  """
  @spec rotate(String.t(), String.t()) :: :ok | :error
  def rotate(key_name, namespace) do
    options = [namespace: namespace]

    case Client.post("/v1/transit/keys/#{key_name}/rotate", "", [], options) do
      {:ok, %{status: status}} when status in [200, 204] ->
        Logger.warning("Rotated key #{key_name} in namespace #{namespace}")
        :ok

      error ->
        Logger.error(
          "Error while rotating key #{key_name} in namespace #{namespace}: #{format_error(error)}"
        )

        :error
    end
  end

  @doc """
  Enables key deletion for the given key in Transit Secrets Engine.
  """
  @spec enable_key_deletion(String.t(), list()) :: :ok | :error
  def enable_key_deletion(key_name, options \\ []) do
    req_body = Jason.encode!(%{deletion_allowed: true})
    headers = [{"Content-Type", "application/json"}]

    case Client.post("/v1/transit/keys/#{key_name}/config", req_body, headers, options) do
      {:ok, %{status: status}} when status in [200, 204] ->
        Logger.warning("Enabled key deletion for key #{key_name}")
        :ok

      error_resp ->
        Logger.error(
          "Encountered error while enabling key deletion for key #{key_name}: #{format_error(error_resp)}"
        )

        :error
    end
  end

  @doc """
  Deletes the given key from Transit Secrets Engine.
  """
  @spec delete_key(String.t(), list()) :: :ok | :error
  def delete_key(key_name, options \\ []) do
    case Client.delete("/v1/transit/keys/#{key_name}", [], options) do
      {:ok, %{status: status}} when status in [200, 204] ->
        Logger.warning("Deleted key #{key_name}")
        :ok

      error_resp ->
        Logger.error(
          "Encountered error while deleting key #{key_name}: #{format_error(error_resp)}"
        )

        :error
    end
  end
end
