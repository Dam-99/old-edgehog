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

defmodule Edgehog.Containers.SecretRef.Deployment.Provisioner.CoreTest do
  use Edgehog.DataCase, async: true

  use Mimic

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.AvailableSecretRefs
  alias Edgehog.Astarte.Device.AvailableSecretRefs.SecretRefStatus
  alias Edgehog.Astarte.Device.CreateSecretRefRequest
  alias Edgehog.Containers.Release.Deployment, as: ReleaseDeployment
  alias Edgehog.Containers.SecretRef.Deployment
  alias Edgehog.Containers.SecretRef.Deployment.Provisioner.Core
  alias Edgehog.Secrets.Client

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)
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

    container = container_fixture(tenant: tenant, secret_refs: [%{secret_id: secret.id}])
    container = Ash.load!(container, :secret_refs, tenant: tenant)

    secret_ref = hd(container.secret_refs)

    secret_ref_deployment =
      Ash.create!(
        Deployment,
        %{secret_ref_id: secret_ref.id, device_id: device.id, state: :received},
        tenant: tenant
      )

    %{
      tenant: tenant,
      device: device,
      secret_ref: secret_ref,
      secret_ref_deployment: secret_ref_deployment
    }
  end

  test "ready?/1 only considers terminal secret ref states ready", _context do
    assert Core.ready?(%{state: :received})
    assert Core.ready?(%{state: :missing})
    assert Core.ready?(%{state: :available})
    refute Core.ready?(%{state: :error})
  end

  test "send_to_device/2 sends the secret ref with deployment metadata", %{
    tenant: tenant,
    device: device,
    secret_ref: secret_ref,
    secret_ref_deployment: deployment
  } do
    release_deployment = %ReleaseDeployment{id: Ecto.UUID.generate()}

    expect(CreateSecretRefRequest, :send_create_secret_ref_request, fn _client,
                                                                       device_id,
                                                                       request ->
      assert device_id == device.device_id
      assert request.id == secret_ref.id
      assert request.deploymentId == release_deployment.id
      assert request.containerId == secret_ref.container_id
      assert request.secretId == secret_ref.secret_id
      assert request.target == secret_ref.target
      :ok
    end)

    assert :ok =
             Core.send_to_device(deployment,
               tenant: tenant,
               deployment: release_deployment
             )
  end

  test "reconcile/2 updates the state reported by AvailableSecretRefs", %{
    tenant: tenant,
    device: device,
    secret_ref: secret_ref,
    secret_ref_deployment: deployment
  } do
    for {status, expected_state} <- [
          {:received, :received},
          {:missing, :missing},
          {:available, :available},
          {:error, :error}
        ] do
      expect(AvailableSecretRefs, :get, fn _client, device_id ->
        assert device_id == device.device_id
        {:ok, [%SecretRefStatus{id: secret_ref.id, status: status}]}
      end)

      assert {:ok, updated} = Core.reconcile(deployment, tenant: tenant)
      assert updated.state == expected_state
    end
  end

  test "reconcile/2 returns :not_found when the ref is not reported", %{
    tenant: tenant,
    secret_ref_deployment: deployment
  } do
    expect(AvailableSecretRefs, :get, fn _client, _device_id -> {:ok, []} end)
    assert :not_found = Core.reconcile(deployment, tenant: tenant)
  end
end
