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

defmodule Edgehog.Containers.Secret.Deployment.Provisioner.CoreTest do
  use Edgehog.DataCase, async: true

  use Mimic

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Astarte.Device.AvailableSecrets
  alias Edgehog.Astarte.Device.AvailableSecrets.SecretStatus
  alias Edgehog.Astarte.Device.CreateSecretRequest
  alias Edgehog.Containers.Release.Deployment, as: ReleaseDeployment
  alias Edgehog.Containers.Secret.Deployment
  alias Edgehog.Containers.Secret.Deployment.Provisioner.Core
  alias Edgehog.Secrets.Client

  setup do
    tenant = tenant_fixture()
    device = device_fixture(tenant: tenant)
    raw_dek = :crypto.strong_rand_bytes(32)
    wrapped_dek = "vault:v1:some-wrapped-base64"

    stub(Client, :post, fn
      "/v1/transit/datakey/plaintext/tenant_kek", _body, _headers, _opts ->
        resp_body =
          Jason.encode!(%{
            "data" => %{
              "plaintext" => Base.encode64(raw_dek),
              "ciphertext" => wrapped_dek
            }
          })

        {:ok, %Req.Response{status: 200, body: resp_body}}

      "/v1/transit/decrypt/tenant_kek", _body, _headers, _opts ->
        resp_body = Jason.encode!(%{"data" => %{"plaintext" => Base.encode64(raw_dek)}})
        {:ok, %Req.Response{status: 200, body: resp_body}}
    end)

    secret = secret_fixture(tenant: tenant, content: "secret-content")

    secret_deployment =
      Ash.create!(
        Deployment,
        %{secret_id: secret.id, device_id: device.id, state: :created},
        tenant: tenant
      )

    %{
      tenant: tenant,
      device: device,
      secret: secret,
      secret_deployment: secret_deployment,
      raw_dek: raw_dek
    }
  end

  test "ready?/1 only considers terminal secret states ready", _context do
    assert Core.ready?(%{state: :created})
    assert Core.ready?(%{state: :received})
    assert Core.ready?(%{state: :missing})
    refute Core.ready?(%{state: :error})
  end

  test "send_to_device/2 sends the decrypted secret with deployment metadata", %{
    tenant: tenant,
    device: device,
    secret: secret,
    secret_deployment: secret_deployment
  } do
    deployment = %ReleaseDeployment{id: Ecto.UUID.generate()}

    expect(CreateSecretRequest, :send_create_secret_request, fn _client, device_id, request ->
      assert device_id == device.device_id
      assert request.id == secret.id
      assert request.deploymentId == deployment.id
      assert request.content == Base.encode64("secret-content")

      :ok
    end)

    assert :ok =
             Core.send_to_device(secret_deployment,
               tenant: tenant,
               deployment: deployment
             )
  end

  test "reconcile/2 updates the state reported by the available-secrets interface", %{
    tenant: tenant,
    device: device,
    secret: secret,
    secret_deployment: secret_deployment
  } do
    for {status, expected_state} <- [
          {:received, :received},
          {:missing, :missing},
          {:created, :created},
          {:error, :error}
        ] do
      expect(AvailableSecrets, :get, fn _client, device_id ->
        assert device_id == device.device_id
        {:ok, [%SecretStatus{id: secret.id, status: status}]}
      end)

      assert {:ok, updated} = Core.reconcile(secret_deployment, tenant: tenant)
      assert updated.state == expected_state
    end
  end

  test "reconcile/2 returns :not_found when the secret is not reported", %{
    tenant: tenant,
    secret_deployment: secret_deployment
  } do
    expect(AvailableSecrets, :get, fn _client, _device_id -> {:ok, []} end)

    assert :not_found = Core.reconcile(secret_deployment, tenant: tenant)
  end

  test "temporary_error?/1 correctly recurses on nested errors", _context do
    error = "connection refused"
    assert Core.temporary_error?({:error, error}) == Core.temporary_error?(error)

    error = %{errors: ["unknown error"]}
    assert Core.temporary_error?({:error, error}) == Core.temporary_error?(error)

    error = :other
    assert Core.temporary_error?({:error, error}) == Core.temporary_error?(error)
  end

  test "temporary_error?/1 returns true for \"connection refused\" errors", _context do
    assert Core.temporary_error?("connection refused")
  end

  test "temporary_error?/1 returns true for 5xx responses", _context do
    assert Core.temporary_error?(%Astarte.Client.APIError{
             status: Enum.random(500..599),
             response: "server error"
           })

    assert Core.temporary_error?(%Edgehog.Error.AstarteAPIError{status: Enum.random(500..599)})
  end

  test "temporary_error?/1 returns true for Edgehog.Error.DeviceOffline errors", _context do
    assert Core.temporary_error?(%Edgehog.Error.DeviceOffline{})
  end

  test "temporary_error?/1 returns false for other unspecified errors", _context do
    refute Core.temporary_error?(:other_unspecified_error)
  end
end
