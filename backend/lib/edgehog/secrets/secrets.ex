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

defmodule Edgehog.Secrets do
  @moduledoc """
  Functionality to interface with OpenBao/Vault APIs for KEK and DEK envelope encryption.
  """

  alias Edgehog.Secrets.Core

  require Logger

  @tenant_kek_key_name "tenant_kek"

  @doc """
  Creates the KEK for the given tenant.
  This function is idempotent when called multiple times with the same arguments.
  """
  @spec create_tenant_kek(String.t(), keyword()) :: :ok | :error
  def create_tenant_kek(tenant_slug, options \\ []) do
    allow_key_export = Keyword.get(options, :allow_key_export, false)
    allow_plaintext_backup = Keyword.get(options, :allow_plaintext_backup, false)
    namespace_tokens = Core.tenant_kek_namespace_tokens(tenant_slug)

    with {:ok, namespace} <- Core.create_nested_namespace(namespace_tokens),
         :ok <- Core.mount_transit_engine(namespace) do
      Core.create_kek(
        @tenant_kek_key_name,
        allow_key_export,
        allow_plaintext_backup,
        namespace
      )
    else
      result ->
        Logger.error("Error creating tenant KEK for #{tenant_slug}: #{inspect(result)}")
        :error
    end
  end

  @doc """
  Lists key names in the given namespace.
  """
  @spec list_keys_names(keyword()) :: {:ok, [String.t()]} | :error
  def list_keys_names(opts \\ []) do
    namespace = Keyword.fetch!(opts, :namespace)
    Core.list_keys(namespace)
  end

  @doc """
  Generates a new Data Encryption Key (DEK) wrapped under the tenant's KEK.
  """
  @spec generate_tenant_dek(String.t(), keyword()) ::
          {:ok, %{plaintext: binary(), ciphertext: String.t()}} | :error
  def generate_tenant_dek(tenant_slug, opts \\ []) do
    namespace_tokens = Core.tenant_kek_namespace_tokens(tenant_slug)
    namespace = Core.tokens_to_namespace(namespace_tokens)
    generate_dek(@tenant_kek_key_name, namespace, opts)
  end

  @doc """
  Generates a new Data Encryption Key (DEK) wrapped under the named transit key.
  Optional `:bits` (128 or 256, default 256).
  """
  @spec generate_dek(String.t(), String.t(), keyword()) ::
          {:ok, %{plaintext: binary(), ciphertext: String.t()}} | :error
  def generate_dek(kek_key_name, namespace, opts \\ []) do
    Core.generate_dek(kek_key_name, namespace, opts)
  end

  @doc """
  Unwraps a DEK ciphertext using the tenant's KEK.
  """
  @spec unwrap_tenant_dek(String.t(), String.t(), keyword()) ::
          {:ok, binary()} | :error
  def unwrap_tenant_dek(tenant_slug, ciphertext, opts \\ []) do
    namespace_tokens = Core.tenant_kek_namespace_tokens(tenant_slug)
    namespace = Core.tokens_to_namespace(namespace_tokens)
    unwrap_dek(@tenant_kek_key_name, ciphertext, namespace, opts)
  end

  @doc """
  Unwraps a DEK ciphertext using the named transit key.
  """
  @spec unwrap_dek(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, binary()} | :error
  def unwrap_dek(kek_key_name, ciphertext, namespace, opts \\ []) do
    Core.unwrap_dek(kek_key_name, ciphertext, namespace, opts)
  end

  @doc """
  Encrypts `payload` using AES-256-GCM with the provided plaintext DEK.
  Returns `{:ok, blob}` where `blob` is an opaque binary containing IV,
  authentication tag, and ciphertext. Pass the blob and DEK to `decrypt_with_dek/2`
  to recover the original payload.
  """
  @spec encrypt_with_dek(binary(), binary()) :: {:ok, binary()}
  def encrypt_with_dek(payload, dek) do
    Core.encrypt_with_dek(payload, dek)
  end

  @doc """
  Decrypts a blob produced by `encrypt_with_dek/2` using the provided plaintext DEK.
  Returns `{:ok, plaintext}` on success, or `:error` if authentication fails.
  """
  @spec decrypt_with_dek(binary(), binary()) :: {:ok, binary()} | :error
  def decrypt_with_dek(blob, dek) do
    Core.decrypt_with_dek(blob, dek)
  end

  @doc """
  Rotates the tenant KEK for the given tenant.
  """
  @spec rotate_tenant_kek(String.t()) :: :ok | :error
  def rotate_tenant_kek(tenant_slug) do
    namespace_tokens = Core.tenant_kek_namespace_tokens(tenant_slug)
    namespace = Core.tokens_to_namespace(namespace_tokens)
    rotate(@tenant_kek_key_name, namespace)
  end

  @doc """
  Rotates a key with the given name and namespace.
  """
  @spec rotate(String.t(), String.t()) :: :ok | :error
  def rotate(key_name, namespace) do
    case Core.rotate(key_name, namespace) do
      :ok ->
        :ok

      error ->
        Logger.error(
          "Error while rotating key #{key_name} in namespace #{namespace}: #{inspect(error)}"
        )

        :error
    end
  end

  @doc """
  Enables key deletion for the given key in Transit engine.
  """
  @spec enable_key_deletion(String.t(), list()) :: :ok | :error
  def enable_key_deletion(key_name, options \\ []) do
    Core.enable_key_deletion(key_name, options)
  end

  @doc """
  Deletes the given key from Transit engine.
  """
  @spec delete_key(String.t(), list()) :: :ok | :error
  def delete_key(key_name, options \\ []) do
    Core.delete_key(key_name, options)
  end
end
