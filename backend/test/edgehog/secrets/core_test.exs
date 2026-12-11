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

defmodule Edgehog.Secrets.CoreTest do
  use ExUnit.Case, async: true
  use Mimic

  alias Edgehog.Secrets.Client
  alias Edgehog.Secrets.Core

  describe "algorithm mappings and namespace helpers" do
    test "tenant_kek_namespace_tokens/1 returns expected tokens" do
      assert Core.tenant_kek_namespace_tokens("tenant-123") == [
               "edgehog_encrypted_data_kek",
               "tenant-123"
             ]
    end

    test "tokens_to_namespace/1 formats path with base namespace" do
      ns = Core.tokens_to_namespace(["edgehog_encrypted_data_kek", "tenant-123"])
      assert String.ends_with?(ns, "edgehog_encrypted_data_kek/tenant-123")
    end
  end

  describe "AEAD encryption with DEK" do
    test "round-trips encrypt_with_dek/2 and decrypt_with_dek/2" do
      dek = :crypto.strong_rand_bytes(32)
      payload = "confidential-tenant-configuration-data-12345"

      assert {:ok, encrypted} = Core.encrypt_with_dek(payload, dek)
      assert is_binary(encrypted)
      assert byte_size(encrypted) > byte_size(payload)

      assert {:ok, ^payload} = Core.decrypt_with_dek(encrypted, dek)
    end

    test "decrypt_with_dek/2 fails when payload is tampered" do
      dek = :crypto.strong_rand_bytes(32)
      payload = "confidential-payload"

      {:ok, <<iv::binary-12, tag::binary-16, ciphertext::binary>>} =
        Core.encrypt_with_dek(payload, dek)

      # Tamper ciphertext
      tampered_ciphertext =
        <<:crypto.exor(binary_part(ciphertext, 0, 1), <<1>>)::binary,
          binary_part(ciphertext, 1, byte_size(ciphertext) - 1)::binary>>

      tampered_blob = iv <> tag <> tampered_ciphertext
      assert :error = Core.decrypt_with_dek(tampered_blob, dek)

      # Tamper tag
      tampered_tag =
        <<:crypto.exor(binary_part(tag, 0, 1), <<1>>)::binary, binary_part(tag, 1, 15)::binary>>

      tampered_tag_blob = iv <> tampered_tag <> ciphertext
      assert :error = Core.decrypt_with_dek(tampered_tag_blob, dek)

      # Wrong DEK
      wrong_dek = :crypto.strong_rand_bytes(32)
      assert :error = Core.decrypt_with_dek(iv <> tag <> ciphertext, wrong_dek)

      # Invalid short blob
      assert_raise FunctionClauseError, fn ->
        Core.decrypt_with_dek("too-short", dek)
      end
    end
  end

  describe "create_nested_namespace/1" do
    test "creates namespaces sequentially" do
      expect(Client, :get, 2, fn _url, _headers, _opts ->
        {:ok, %Req.Response{status: 404}}
      end)

      expect(Client, :post, 2, fn _url, _body, _headers, _opts ->
        {:ok, %Req.Response{status: 200}}
      end)

      assert {:ok, full_ns} =
               Core.create_nested_namespace(["edgehog_encrypted_data_kek", "tenant-abc"])

      assert String.ends_with?(full_ns, "edgehog_encrypted_data_kek/tenant-abc")
    end
  end

  describe "mount_transit_engine/1" do
    test "returns :ok on status 204" do
      expect(Client, :post, fn "/v1/sys/mounts/transit", _body, _headers, _opts ->
        {:ok, %Req.Response{status: 204}}
      end)

      assert :ok = Core.mount_transit_engine("/edgehog_encrypted_data_kek/tenant-abc")
    end

    test "returns :ok when already in use" do
      expect(Client, :post, fn "/v1/sys/mounts/transit", _body, _headers, _opts ->
        {:ok, %Req.Response{status: 400, body: "path is already in use at transit"}}
      end)

      assert :ok = Core.mount_transit_engine("/edgehog_encrypted_data_kek/tenant-abc")
    end

    test "returns :error on unexpected HTTP failure" do
      expect(Client, :post, fn "/v1/sys/mounts/transit", _body, _headers, _opts ->
        {:ok, %Req.Response{status: 500, body: "Internal Server Error"}}
      end)

      assert :error = Core.mount_transit_engine("/edgehog_encrypted_data_kek/tenant-abc")
    end
  end

  describe "generate_dek/3 and unwrap_dek/4" do
    test "generate_dek/3 parses plaintext and ciphertext" do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:some-wrapped-base64"

      resp_body =
        Jason.encode!(%{
          "data" => %{
            "plaintext" => Base.encode64(raw_dek),
            "ciphertext" => wrapped_dek
          }
        })

      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek",
                               _body,
                               _headers,
                               _opts ->
        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      assert {:ok, %{plaintext: ^raw_dek, ciphertext: ^wrapped_dek}} =
               Core.generate_dek("tenant_kek", "tenant-ns")
    end

    test "unwrap_dek/4 unwraps ciphertext to plaintext" do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:some-wrapped-base64"

      resp_body =
        Jason.encode!(%{
          "data" => %{
            "plaintext" => Base.encode64(raw_dek)
          }
        })

      expect(Client, :post, fn "/v1/transit/decrypt/tenant_kek", _body, _headers, _opts ->
        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      assert {:ok, ^raw_dek} =
               Core.unwrap_dek("tenant_kek", wrapped_dek, "tenant-ns")
    end
  end

  describe "encrypt/3 and decrypt/3" do
    test "encrypts plaintext using Transit engine" do
      plaintext = "sample-secret"
      vault_ciphertext = "vault:v1:ciphertext123"

      resp_body =
        Jason.encode!(%{
          "data" => %{
            "ciphertext" => vault_ciphertext
          }
        })

      expect(Client, :post, fn "/v1/transit/encrypt/tenant_kek", body, _headers, _opts ->
        assert Jason.decode!(body)["plaintext"] == Base.encode64(plaintext)
        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      assert {:ok, ^vault_ciphertext} =
               Core.encrypt("tenant_kek", plaintext, namespace: "tenant-ns")
    end

    test "decrypts ciphertext using Transit engine" do
      plaintext = "sample-secret"
      vault_ciphertext = "vault:v1:ciphertext123"

      resp_body =
        Jason.encode!(%{
          "data" => %{
            "plaintext" => Base.encode64(plaintext)
          }
        })

      expect(Client, :post, fn "/v1/transit/decrypt/tenant_kek", body, _headers, _opts ->
        assert Jason.decode!(body)["ciphertext"] == vault_ciphertext
        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      assert {:ok, ^plaintext} =
               Core.decrypt("tenant_kek", vault_ciphertext, namespace: "tenant-ns")
    end
  end

  describe "key management: rotate, enable_key_deletion, delete_key" do
    test "enable_key_deletion/2 and delete_key/2" do
      expect(Client, :post, fn "/v1/transit/keys/my_key/config", body, _headers, _opts ->
        assert Jason.decode!(body) == %{"deletion_allowed" => true}
        {:ok, %Req.Response{status: 200}}
      end)

      expect(Client, :delete, fn "/v1/transit/keys/my_key", _headers, _opts ->
        {:ok, %Req.Response{status: 204}}
      end)

      assert :ok = Core.enable_key_deletion("my_key", namespace: "ns")
      assert :ok = Core.delete_key("my_key", namespace: "ns")
    end
  end
end
