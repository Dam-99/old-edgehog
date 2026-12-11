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

defmodule Edgehog.SecretsTest do
  use ExUnit.Case, async: true
  use Mimic

  alias Edgehog.Secrets
  alias Edgehog.Secrets.Client

  @tenant_slug "tenant-acme"
  @tenant_kek_name "tenant_kek"

  describe "create_tenant_kek/3" do
    test "creates namespace, mounts transit, creates keypair and returns Key struct" do
      # Mock namespace existence check & creation
      expect(Client, :get, 2, fn _url, _headers, _opts ->
        {:ok, %Req.Response{status: 404}}
      end)

      expect(Client, :post, 2, fn _url, _body, _headers, _opts ->
        {:ok, %Req.Response{status: 200}}
      end)

      # Mock mount transit engine
      expect(Client, :post, fn "/v1/sys/mounts/transit", _body, _headers, _opts ->
        {:ok, %Req.Response{status: 204}}
      end)

      expect(Client, :post, fn "/v1/transit/keys/" <> @tenant_kek_name, _body, _headers, _opts ->
        {:ok, %Req.Response{status: 204}}
      end)

      assert :ok = Secrets.create_tenant_kek(@tenant_slug)
    end

    test "handles errors during creation gracefully" do
      expect(Client, :get, fn _url, _headers, _opts ->
        {:ok, %Req.Response{status: 500, body: "error"}}
      end)

      assert :error = Secrets.create_tenant_kek(@tenant_slug)
    end
  end

  describe "DEK Envelope Encryption round-trip" do
    test "generate_tenant_dek/2, unwrap_tenant_dek/3, encrypt_with_dek/2, and decrypt_with_dek/2" do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:wrapped-key-ciphertext"

      gen_response =
        Jason.encode!(%{
          "data" => %{
            "plaintext" => Base.encode64(raw_dek),
            "ciphertext" => wrapped_dek
          }
        })

      unwrap_response =
        Jason.encode!(%{
          "data" => %{
            "plaintext" => Base.encode64(raw_dek)
          }
        })

      # Mock generate DEK
      expect(Client, :post, fn "/v1/transit/datakey/plaintext/" <> @tenant_kek_name,
                               _body,
                               _headers,
                               opts ->
        ns = Keyword.get(opts, :namespace)
        assert ns =~ "edgehog_encrypted_data_kek/#{@tenant_slug}"
        {:ok, %Req.Response{status: 200, body: gen_response}}
      end)

      # 1. Generate tenant DEK
      assert {:ok, %{plaintext: dek_pt, ciphertext: dek_ct}} =
               Secrets.generate_tenant_dek(@tenant_slug)

      assert dek_pt == raw_dek
      assert dek_ct == wrapped_dek

      # 2. Local AEAD encryption with DEK
      sensitive_data = "sensitive-device-secret-payload"
      assert {:ok, encrypted_blob} = Secrets.encrypt_with_dek(sensitive_data, dek_pt)

      # Mock unwrap DEK
      expect(Client, :post, fn "/v1/transit/decrypt/" <> @tenant_kek_name, body, _headers, opts ->
        assert Jason.decode!(body)["ciphertext"] == wrapped_dek
        ns = Keyword.get(opts, :namespace)
        assert ns =~ "edgehog_encrypted_data_kek/#{@tenant_slug}"
        {:ok, %Req.Response{status: 200, body: unwrap_response}}
      end)

      # 3. Unwrap DEK using KEK
      assert {:ok, unwrapped_dek} = Secrets.unwrap_tenant_dek(@tenant_slug, dek_ct)
      assert unwrapped_dek == dek_pt

      # 4. Local AEAD decryption with unwrapped DEK
      assert {:ok, ^sensitive_data} = Secrets.decrypt_with_dek(encrypted_blob, unwrapped_dek)
    end
  end

  describe "key rotation" do
    test "rotate_tenant_kek/1 rotates key" do
      expect(Client, :post, fn "/v1/transit/keys/" <> @tenant_kek_name <> "/rotate",
                               _body,
                               _headers,
                               _opts ->
        {:ok, %Req.Response{status: 204}}
      end)

      assert :ok = Secrets.rotate_tenant_kek(@tenant_slug)
    end
  end
end
