# This file is part of Edgehog.
#
# Copyright 2021 - 2026 SECO Mind Srl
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

defmodule Edgehog.Containers.SecretTest do
  use Edgehog.DataCase, async: true

  use Mimic

  import Edgehog.ContainersFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers.Secret
  alias Edgehog.Secrets.Client
  alias Edgehog.Secrets.Core

  describe "secrets" do
    setup do
      tenant = tenant_fixture()
      %{tenant: tenant}
    end

    test "creates secret and encrypts content with generated DEK", %{tenant: tenant} do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:some-wrapped-base64"

      resp_body =
        Jason.encode!(%{
          "data" => %{
            "plaintext" => Base.encode64(raw_dek),
            "ciphertext" => wrapped_dek
          }
        })

      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek", body, _headers, opts ->
        assert Jason.decode!(body) == %{"bits" => 256}
        assert String.ends_with?(opts[:namespace], "edgehog_encrypted_data_kek/#{tenant.slug}")

        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      secret =
        secret_fixture(
          tenant: tenant,
          name: "my_secret",
          content: "secret_content"
        )

      assert secret.name == "my_secret"
      assert secret.dek == wrapped_dek
      assert secret.encrypted_content != "secret_content"
      assert byte_size(secret.encrypted_content) == 12 + 16 + byte_size("secret_content")
      assert {:ok, "secret_content"} == Core.decrypt_with_dek(secret.encrypted_content, raw_dek)
    end

    test "fails to create secret when DEK generation fails", %{tenant: tenant} do
      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek",
                               _body,
                               _headers,
                               _opts ->
        {:ok, %Req.Response{status: 500, body: "vault unavailable"}}
      end)

      assert {:error, error} =
               Secret
               |> Ash.Changeset.for_create(:create, %{
                 name: "my_secret",
                 content: "secret_content"
               })
               |> Ash.create(tenant: tenant)

      assert %Ash.Error.Invalid{errors: [%{field: :content, message: "failed to encrypt secret"}]} =
               error
    end

    test "fails to create secret when required attributes are missing", %{tenant: tenant} do
      assert {:error, %Ash.Error.Invalid{}} =
               Secret
               |> Ash.Changeset.for_create(:create, %{name: "missing_content"})
               |> Ash.create(tenant: tenant)

      assert {:error, %Ash.Error.Invalid{}} =
               Secret
               |> Ash.Changeset.for_create(:create, %{content: "missing_name"})
               |> Ash.create(tenant: tenant)
    end

    test "loads and decrypts :content calculation", %{tenant: tenant} do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:some-wrapped-base64"

      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek",
                               _body,
                               _headers,
                               _opts ->
        resp_body =
          Jason.encode!(%{
            "data" => %{
              "plaintext" => Base.encode64(raw_dek),
              "ciphertext" => wrapped_dek
            }
          })

        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      secret =
        secret_fixture(
          tenant: tenant,
          name: "decryptable_secret",
          content: "super_secret_value"
        )

      expect(Client, :post, fn "/v1/transit/decrypt/tenant_kek", body, _headers, opts ->
        assert Jason.decode!(body) == %{"ciphertext" => wrapped_dek}
        assert String.ends_with?(opts[:namespace], "edgehog_encrypted_data_kek/#{tenant.slug}")

        resp_body =
          Jason.encode!(%{
            "data" => %{
              "plaintext" => Base.encode64(raw_dek)
            }
          })

        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      loaded_secret = Ash.load!(secret, [:content], tenant: tenant)
      assert loaded_secret.content == "super_secret_value"
    end

    test "returns error when unwrapping DEK fails during :content calculation", %{tenant: tenant} do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:some-wrapped-base64"

      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek",
                               _body,
                               _headers,
                               _opts ->
        resp_body =
          Jason.encode!(%{
            "data" => %{
              "plaintext" => Base.encode64(raw_dek),
              "ciphertext" => wrapped_dek
            }
          })

        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      secret =
        secret_fixture(
          tenant: tenant,
          name: "broken_unwrap_secret",
          content: "super_secret_value"
        )

      expect(Client, :post, fn "/v1/transit/decrypt/tenant_kek", _body, _headers, _opts ->
        {:ok, %Req.Response{status: 400, body: "invalid ciphertext"}}
      end)

      assert {:error, _error} = Ash.load(secret, [:content], tenant: tenant)
    end

    test "destroys secret", %{tenant: tenant} do
      raw_dek = :crypto.strong_rand_bytes(32)

      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek",
                               _body,
                               _headers,
                               _opts ->
        resp_body =
          Jason.encode!(%{
            "data" => %{
              "plaintext" => Base.encode64(raw_dek),
              "ciphertext" => "vault:v1:wrapped"
            }
          })

        {:ok, %Req.Response{status: 200, body: resp_body}}
      end)

      secret = secret_fixture(tenant: tenant, name: "temp_secret", content: "temp_value")

      assert :ok = Ash.destroy(secret, tenant: tenant)
      assert {:error, %Ash.Error.Invalid{}} = Ash.get(Secret, secret.id, tenant: tenant)
    end
  end
end
