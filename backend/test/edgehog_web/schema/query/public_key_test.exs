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

defmodule EdgehogWeb.Schema.Query.PublicKeyTest do
  use EdgehogWeb.GraphqlCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers

  describe "publicKey and publicKeys queries" do
    test "fetches a public key and lists all public keys", %{tenant: tenant} do
      public_key = public_key_fixture(tenant: tenant, label: "key-alpha")
      relay_id = AshGraphql.Resource.encode_relay_id(public_key)

      fetched =
        [tenant: tenant, id: relay_id]
        |> public_key_query()
        |> extract_result!()

      assert %{
               "id" => ^relay_id,
               "label" => "key-alpha",
               "fingerprint" => fingerprint
             } = fetched

      assert fingerprint == public_key.fingerprint

      listed =
        [tenant: tenant]
        |> public_keys_query()
        |> extract_result!()

      assert %{
               "edges" => [%{"node" => %{"id" => ^relay_id, "label" => "key-alpha"}}]
             } = listed

      other_tenant = tenant_fixture()

      assert %{data: %{"publicKey" => nil}} =
               public_key_query(tenant: other_tenant, id: relay_id)
    end

    test "returns device-reported public keys with nil label and pem", %{tenant: tenant} do
      fingerprint = String.duplicate("f", 64)
      {:ok, stub} = Containers.register_device_public_key(fingerprint, tenant: tenant)
      relay_id = AshGraphql.Resource.encode_relay_id(stub)

      fetched =
        [tenant: tenant, id: relay_id]
        |> public_key_query()
        |> extract_result!()

      assert %{
               "id" => ^relay_id,
               "label" => nil,
               "pem" => nil,
               "fingerprint" => ^fingerprint
             } = fetched

      listed =
        [tenant: tenant]
        |> public_keys_query()
        |> extract_result!()

      assert %{
               "edges" => [
                 %{
                   "node" => %{
                     "id" => ^relay_id,
                     "label" => nil,
                     "pem" => nil,
                     "fingerprint" => ^fingerprint
                   }
                 }
               ]
             } = listed
    end
  end

  defp public_key_query(opts) do
    default_document = """
    query GetPublicKey($id: ID!) {
      publicKey(id: $id) {
        id
        label
        pem
        fingerprint
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)
    {id, opts} = Keyword.pop!(opts, :id)
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema,
      variables: %{"id" => id},
      context: %{tenant: tenant, actor: %{}}
    )
  end

  defp public_keys_query(opts) do
    default_document = """
    query ListPublicKeys {
      publicKeys {
        edges {
          node {
            id
            label
            pem
            fingerprint
          }
        }
      }
    }
    """

    {tenant, opts} = Keyword.pop!(opts, :tenant)
    document = Keyword.get(opts, :document, default_document)

    Absinthe.run!(document, EdgehogWeb.Schema, context: %{tenant: tenant, actor: %{}})
  end

  defp extract_result!(result) do
    refute :errors in Map.keys(result)
    assert %{data: data} = result
    [{_field, value}] = Map.to_list(data)
    assert value
    value
  end
end
