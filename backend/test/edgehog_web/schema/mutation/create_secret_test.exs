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

defmodule EdgehogWeb.Schema.Mutation.CreateSecretTest do
  use EdgehogWeb.GraphqlCase, async: true

  use Mimic

  import Edgehog.ContainersFixtures

  alias Edgehog.Containers.Secret
  alias Edgehog.Secrets.Client
  alias Edgehog.Secrets.Core

  describe "createSecret mutation" do
    test "creates secret with valid data", %{tenant: tenant} do
      raw_dek = :crypto.strong_rand_bytes(32)
      wrapped_dek = "vault:v1:wrapped"
      name = "my_secret"
      content = "super_secret_content"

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

      secret_data =
        [tenant: tenant, name: name, content: content]
        |> create_secret_mutation()
        |> extract_result!()

      assert secret_data["name"] == name
      assert secret_data["insertedAt"]

      {:ok, %{id: secret_id}} = AshGraphql.Resource.decode_relay_id(secret_data["id"])
      secret = Ash.get!(Secret, secret_id, tenant: tenant)

      assert secret.dek == wrapped_dek
      assert {:ok, ^content} = Core.decrypt_with_dek(secret.encrypted_content, raw_dek)
    end

    test "returns error when Vault DEK generation fails", %{tenant: tenant} do
      expect(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek",
                               _body,
                               _headers,
                               _opts ->
        {:ok, %Req.Response{status: 500, body: "vault error"}}
      end)

      error =
        [tenant: tenant, name: "my_secret", content: "secret_content"]
        |> create_secret_mutation()
        |> extract_error!()

      assert error.code == "invalid_attribute"
      assert error.fields == [:content]
      assert error.message == "failed to encrypt secret"
    end

    test "returns error when required fields are missing", %{tenant: tenant} do
      document = """
      mutation CreateSecret($input: CreateSecretInput!) {
        createSecret(input: $input) {
          result {
            id
          }
        }
      }
      """

      result =
        Absinthe.run!(document, EdgehogWeb.Schema,
          variables: %{"input" => %{}},
          context: %{tenant: tenant, actor: %{}}
        )

      assert %{errors: [%{message: message}]} = result
      refute Map.has_key?(result, :data)
      assert message =~ ~s(In field "content": Expected type "String!", found null.)
      assert message =~ ~s(In field "name": Expected type "String!", found null.)
    end
  end

  def create_secret_mutation(opts) do
    default_document = """
    mutation CreateSecret($input: CreateSecretInput!) {
      createSecret(input: $input) {
        result {
          id
          name
          insertedAt
        }
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)

    input = %{
      "name" => opts[:name] || unique_secret_name(),
      "content" => opts[:content] || unique_secret_content()
    }

    variables = %{"input" => input}
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema,
      variables: variables,
      context: %{tenant: tenant, actor: %{}}
    )
  end

  def extract_result!(result) do
    assert %{
             data: %{
               "createSecret" => %{
                 "result" => secret
               }
             }
           } = result

    refute :errors in Map.keys(result)
    assert secret

    secret
  end

  def extract_error!(result) do
    assert %{
             data: %{
               "createSecret" => nil
             },
             errors: [error]
           } = result

    error
  end
end
