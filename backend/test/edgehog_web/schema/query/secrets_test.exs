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

defmodule EdgehogWeb.Schema.Query.SecretsTest do
  use EdgehogWeb.GraphqlCase, async: true

  use Mimic

  import Edgehog.ContainersFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Secrets.Client

  describe "secrets queries" do
    test "no secrets at startup", %{tenant: tenant} do
      data = [tenant: tenant] |> secrets_query() |> extract_result!()
      assert %{"secrets" => %{"edges" => []}} = data
    end

    test "returns all secrets when present", %{tenant: tenant} do
      stub_dek_generation()

      fixture1 = secret_fixture(tenant: tenant)
      fixture2 = secret_fixture(tenant: tenant)
      fixture3 = secret_fixture(tenant: tenant)

      data = [tenant: tenant] |> secrets_query() |> extract_result!()

      assert %{"secrets" => %{"edges" => secrets}} = data
      assert length(secrets) == 3

      returned =
        Map.new(secrets, fn %{"node" => node} ->
          {:ok, %{id: id}} = AshGraphql.Resource.decode_relay_id(node["id"])
          {id, node}
        end)

      for fix <- [fixture1, fixture2, fixture3] do
        assert returned[fix.id]["name"] == fix.name
        assert returned[fix.id]["insertedAt"]
      end
    end

    test "does not return secrets belonging to other tenants", %{tenant: tenant} do
      stub_dek_generation()

      other_tenant = tenant_fixture()
      _other_secret = secret_fixture(tenant: other_tenant)
      own_secret = secret_fixture(tenant: tenant)

      data = [tenant: tenant] |> secrets_query() |> extract_result!()

      assert %{"secrets" => %{"edges" => [%{"node" => node}]}} = data
      assert node["name"] == own_secret.name
    end

    test "does not expose sensitive fields on Secret type", %{tenant: tenant} do
      for field <- ["content", "dek", "encryptedContent"] do
        document = """
        query {
          secrets {
            edges {
              node {
                #{field}
              }
            }
          }
        }
        """

        result = secrets_query(tenant: tenant, document: document)
        assert %{errors: [%{message: message}]} = result
        assert message =~ ~s(Cannot query field "#{field}" on type "Secret")
      end
    end
  end

  defp stub_dek_generation do
    raw_dek = :crypto.strong_rand_bytes(32)

    resp_body =
      Jason.encode!(%{
        "data" => %{
          "plaintext" => Base.encode64(raw_dek),
          "ciphertext" => "vault:v1:wrapped"
        }
      })

    stub(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek", _body, _headers, _opts ->
      {:ok, %Req.Response{status: 200, body: resp_body}}
    end)
  end

  defp secrets_query(opts) do
    default_document = """
    query {
      secrets {
        edges {
          node {
            id
            name
            insertedAt
          }
        }
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema, context: %{tenant: tenant, actor: %{}})
  end

  def extract_result!(result) do
    refute :errors in Map.keys(result)
    assert %{data: data} = result
    assert data

    data
  end
end
