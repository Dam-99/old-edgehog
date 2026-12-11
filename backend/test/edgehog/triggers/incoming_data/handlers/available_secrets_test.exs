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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailableSecretsTest do
  use Edgehog.DataCase, async: true

  use Mimic

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers.Secret.Deployment
  alias Edgehog.Secrets.Client
  alias Edgehog.Triggers.IncomingData.Handlers.AvailableSecrets

  setup do
    tenant = tenant_fixture()
    realm = Edgehog.AstarteFixtures.realm_fixture(tenant: tenant)
    device = device_fixture(realm_id: realm.id, tenant: tenant)

    raw_dek = :crypto.strong_rand_bytes(32)

    resp_body =
      Jason.encode!(%{
        "data" => %{
          "plaintext" => Base.encode64(raw_dek),
          "ciphertext" => "vault:v1:some-wrapped-base64"
        }
      })

    stub(Client, :post, fn "/v1/transit/datakey/plaintext/tenant_kek", _body, _headers, _opts ->
      {:ok, %Req.Response{status: 200, body: resp_body}}
    end)

    secret = secret_fixture(tenant: tenant)

    secret_deployment =
      Ash.create!(
        Deployment,
        %{
          secret_id: secret.id,
          device_id: device.id,
          state: :created
        },
        tenant: tenant
      )

    context = %{
      realm_id: realm.id,
      device_id: device.device_id,
      tenant: tenant
    }

    %{
      tenant: tenant,
      device: device,
      secret: secret,
      secret_deployment: secret_deployment,
      context: context
    }
  end

  test "updates secret deployment states from Astarte status events", %{
    tenant: tenant,
    secret: secret,
    secret_deployment: secret_deployment,
    context: context
  } do
    for {status, expected_state} <- [
          {"Created", :created},
          {"Received", :received},
          {"Missing", :missing},
          {"Error", :error}
        ] do
      event = %{path: "/#{secret.id}/status", value: status}

      assert {:ok, _updated} = AvailableSecrets.handle_event(event, [], context)

      assert Ash.get!(Deployment, secret_deployment.id, tenant: tenant).state == expected_state
    end
  end

  test "destroys the secret deployment when Astarte unsets its status", %{
    tenant: tenant,
    secret: secret,
    secret_deployment: secret_deployment,
    context: context
  } do
    event = %{path: "/#{secret.id}/status", value: nil}

    assert {:ok, _secret_deployment} = AvailableSecrets.handle_event(event, [], context)

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.get(Deployment, secret_deployment.id, tenant: tenant)
  end

  test "returns errors for invalid paths and statuses", %{secret: secret, context: context} do
    assert {:error, :invalid_event_path} =
             AvailableSecrets.handle_event(
               %{path: "/#{secret.id}/invalid", value: "Created"},
               [],
               context
             )

    assert {:error, :invalid_secret_status} =
             AvailableSecrets.handle_event(
               %{path: "/#{secret.id}/status", value: "Unknown"},
               [],
               context
             )
  end
end
