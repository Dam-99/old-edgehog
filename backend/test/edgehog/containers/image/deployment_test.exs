#
# This file is part of Edgehog.
#
# Copyright 2025-2026 SECO Mind Srl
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

defmodule Edgehog.Containers.Image.DeploymentTest do
  @moduledoc false
  use Edgehog.DataCase, async: true

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.TenantsFixtures

  alias Edgehog.Containers
  alias Edgehog.Triggers.IncomingData.Handlers.AvailableImages

  setup do
    tenant = tenant_fixture()
    image = image_fixture(tenant: tenant)

    %{tenant: tenant, image: image}
  end

  describe "Image deployment" do
    test "reuses copied image deployment across containers in the same release", %{
      tenant: tenant,
      image: image
    } do
      release =
        release_fixture(tenant: tenant, containers: 2, container_params: [image: image])

      device = device_fixture(tenant: tenant)

      deployment =
        deployment_fixture(tenant: tenant, device_id: device.id, release_id: release.id)

      [container_deployment1, container_deployment2] =
        deployment
        |> Ash.load!(container_deployments: [image_deployment: [:image]])
        |> Map.get(:container_deployments)

      assert container_deployment1.image_deployment.id ==
               container_deployment2.image_deployment.id

      assert container_deployment1.image_deployment.image_id != image.id
      assert container_deployment1.image_deployment.image.reference == image.reference
    end

    test "updates image size from device", %{tenant: tenant} do
      deployment = image_deployment_fixture(tenant: tenant)

      assert {:ok, _updated} =
               Containers.update_image_deployment(
                 deployment,
                 %{size: 3_000_000_000},
                 tenant: tenant
               )

      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)

      assert saved.size == 3_000_000_000
    end

    test "updates image verification status from device", %{tenant: tenant} do
      deployment = image_deployment_fixture(tenant: tenant)
      assert deployment.verified == nil

      Enum.reduce([true, false, nil], deployment, fn value, acc ->
        assert {:ok, updated} =
                 Containers.update_image_deployment(
                   acc,
                   %{verified: value},
                   tenant: tenant
                 )

        saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)
        assert saved.verified == value
        updated
      end)
    end

    test "updates image status from Astarte trigger", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      event = %{
        path: "/#{deployment.image_id}/status",
        value: "Pulling"
      }

      assert {:ok, _updated} =
               AvailableImages.handle_event(event, [], %{
                 tenant: tenant,
                 realm_id: device.realm_id,
                 device_id: device.device_id
               })

      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)

      assert saved.status == "Pulling"
    end

    test "updates image size from Astarte trigger", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      event = %{
        path: "/#{deployment.image_id}/size",
        value: 3_000_000_000
      }

      assert {:ok, _updated} =
               AvailableImages.handle_event(event, [], %{
                 tenant: tenant,
                 realm_id: device.realm_id,
                 device_id: device.device_id
               })

      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)

      assert saved.size == 3_000_000_000
    end

    test "updates Docker image ID from Astarte trigger", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      event = %{
        path: "/#{deployment.image_id}/imageId",
        value: "sha256:abc123"
      }

      assert {:ok, _updated} =
               AvailableImages.handle_event(event, [], %{
                 tenant: tenant,
                 realm_id: device.realm_id,
                 device_id: device.device_id
               })

      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)

      assert saved.docker_image_id == "sha256:abc123"
    end

    test "updates image repository tags from Astarte trigger", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      event = %{
        path: "/#{deployment.image_id}/repoTags",
        value: ["nginx:latest", "nginx:1.27"]
      }

      assert {:ok, _updated} =
               AvailableImages.handle_event(event, [], %{
                 tenant: tenant,
                 realm_id: device.realm_id,
                 device_id: device.device_id
               })

      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)

      assert saved.repo_tags == ["nginx:latest", "nginx:1.27"]
    end

    test "updates image repository digests from Astarte trigger", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      event = %{
        path: "/#{deployment.image_id}/repoDigests",
        value: ["nginx@sha256:abc123", "nginx@sha256:def456"]
      }

      assert {:ok, _updated} =
               AvailableImages.handle_event(event, [], %{
                 tenant: tenant,
                 realm_id: device.realm_id,
                 device_id: device.device_id
               })

      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)

      assert saved.repo_digests == ["nginx@sha256:abc123", "nginx@sha256:def456"]
    end

    test "clears image status when Astarte unsets the property", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      context = %{
        tenant: tenant,
        realm_id: device.realm_id,
        device_id: device.device_id
      }

      event = %{path: "/#{deployment.image_id}/status", value: "Pulling"}
      assert {:ok, _} = AvailableImages.handle_event(event, [], context)
      unset_event = %{event | value: nil}
      assert {:ok, _} = AvailableImages.handle_event(unset_event, [], context)
      saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)
      assert saved.status == nil
    end

    test "updates and clears image verified status from Astarte trigger", %{tenant: tenant} do
      device = device_fixture(tenant: tenant)
      deployment = image_deployment_fixture(tenant: tenant, device_id: device.id)

      context = %{
        tenant: tenant,
        realm_id: device.realm_id,
        device_id: device.device_id
      }

      for value <- [true, false, nil] do
        event = %{path: "/#{deployment.image_id}/verified", value: value}
        assert {:ok, _} = AvailableImages.handle_event(event, [], context)
        saved = Ash.get!(Edgehog.Containers.Image.Deployment, deployment.id, tenant: tenant)
        assert saved.verified == value
      end
    end

    test "ignores unset verified property from Astarte trigger when image deployment is missing",
         %{tenant: tenant} do
      device = device_fixture(tenant: tenant)

      event = %{path: "/#{Ash.UUID.generate()}/verified", value: nil}

      assert :ok =
               AvailableImages.handle_event(event, [], %{
                 tenant: tenant,
                 realm_id: device.realm_id,
                 device_id: device.device_id
               })
    end

    test "reuses unchanged image deployment across release deployments on the same device", %{
      tenant: tenant,
      image: image
    } do
      release1 =
        release_fixture(tenant: tenant, containers: 1, container_params: [image: image])

      release2 =
        release_fixture(tenant: tenant, containers: 1, container_params: [image: image])

      device = device_fixture(tenant: tenant)

      deployment1 =
        deployment_fixture(tenant: tenant, device_id: device.id, release_id: release1.id)

      deployment2 =
        deployment_fixture(tenant: tenant, device_id: device.id, release_id: release2.id)

      [container_deployment1] =
        deployment1
        |> Ash.load!(container_deployments: [image_deployment: [:image]])
        |> Map.get(:container_deployments)

      [container_deployment2] =
        deployment2
        |> Ash.load!(container_deployments: [image_deployment: [:image]])
        |> Map.get(:container_deployments)

      assert container_deployment1.image_deployment.id ==
               container_deployment2.image_deployment.id

      assert container_deployment1.image_deployment.image_id != image.id
      assert container_deployment1.image_deployment.image.reference == image.reference
    end

    test "copies image credentials and tracks provenance onto deployed image copy", %{
      tenant: tenant
    } do
      credentials = image_credentials_fixture(tenant: tenant)

      image =
        image_fixture(
          tenant: tenant,
          image_credentials_id: credentials.id
        )

      release =
        release_fixture(tenant: tenant, containers: 1, container_params: [image: image])

      device = device_fixture(tenant: tenant)

      deployment =
        deployment_fixture(tenant: tenant, device_id: device.id, release_id: release.id)

      [container_deployment] =
        deployment
        |> Ash.load!(container_deployments: [image_deployment: [image: [:credentials]]])
        |> Map.get(:container_deployments)

      deployed_image = container_deployment.image_deployment.image

      assert deployed_image.source_image_id == image.id
      assert deployed_image.image_credentials_id != credentials.id
      assert deployed_image.credentials.source_image_credentials_id == credentials.id
      assert deployed_image.credentials.label == credentials.label
      assert deployed_image.credentials.username == credentials.username
      assert deployed_image.credentials.password == credentials.password

      # Updating the plain credentials does not alter the copied credentials on the deployed image
      credentials
      |> Ash.Changeset.for_update(:update, %{password: "updated-password"}, tenant: tenant)
      |> Ash.update!(tenant: tenant)

      reloaded_deployed_image =
        Edgehog.Containers.Image
        |> Ash.get!(deployed_image.id, tenant: tenant)
        |> Ash.load!(:credentials, tenant: tenant)

      assert reloaded_deployed_image.credentials.password == credentials.password
    end

    test "fails if registry_host is not in the list of allowed registries, tenant has enforce_allowed_registries enabled",
         %{tenant: tenant} do
      image = image_fixture(registry_host: "not.allowed.com", tenant: tenant)

      _allowed_registry =
        Ash.create!(Edgehog.Containers.AllowedRegistry, %{registry: "allowed.example.com"},
          tenant: tenant
        )

      changeset =
        Ash.Changeset.for_update(tenant, :update_config, %{
          config: %{enforce_allowed_registries: true}
        })

      tenant = Ash.update!(changeset)

      release =
        release_fixture(tenant: tenant, containers: 1, container_params: [image: image])

      device = device_fixture(tenant: tenant)

      assert_raise Ash.Error.Invalid,
                   ~r/Registry host .* is not in the list of allowed registries/,
                   fn ->
                     deployment_fixture(
                       tenant: tenant,
                       device_id: device.id,
                       release_id: release.id
                     )
                   end
    end

    test "fails if registry_host is not set, tenant has enforce_allowed_registries enabled", %{
      tenant: tenant,
      image: image
    } do
      _allowed_registry =
        Ash.create!(Edgehog.Containers.AllowedRegistry, %{registry: "allowed.example.com"},
          tenant: tenant
        )

      changeset =
        Ash.Changeset.for_update(tenant, :update_config, %{
          config: %{enforce_allowed_registries: true}
        })

      tenant = Ash.update!(changeset)

      release =
        release_fixture(tenant: tenant, containers: 1, container_params: [image: image])

      device = device_fixture(tenant: tenant)

      assert_raise Ash.Error.Invalid,
                   ~r/Registry host is not set for the image, and the tenant has enforce_allowed_registries enabled./,
                   fn ->
                     deployment_fixture(
                       tenant: tenant,
                       device_id: device.id,
                       release_id: release.id
                     )
                   end
    end

    test "succeeds if registry_host is in the list of allowed registries, tenant has enforce_allowed_registries enabled",
         %{tenant: tenant} do
      image = image_fixture(registry_host: "allowed.example.com", tenant: tenant)

      _allowed_registry =
        Ash.create!(Edgehog.Containers.AllowedRegistry, %{registry: image.registry_host},
          tenant: tenant
        )

      changeset =
        Ash.Changeset.for_update(tenant, :update_config, %{
          config: %{enforce_allowed_registries: true}
        })

      tenant = Ash.update!(changeset)

      release =
        release_fixture(tenant: tenant, containers: 1, container_params: [image: image])

      device = device_fixture(tenant: tenant)

      deployment =
        deployment_fixture(tenant: tenant, device_id: device.id, release_id: release.id)

      assert deployment.state == :pending
    end
  end
end
