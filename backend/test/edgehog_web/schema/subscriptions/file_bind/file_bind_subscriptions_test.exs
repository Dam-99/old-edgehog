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

defmodule EdgehogWeb.Schema.Subscriptions.FileBind.FileBindSubscriptionsTest do
  @moduledoc false
  use EdgehogWeb.SubsCase

  import Edgehog.ContainersFixtures
  import Edgehog.DevicesFixtures
  import Edgehog.FilesFixtures

  alias Edgehog.Containers
  alias Edgehog.Containers.FileBind
  alias Edgehog.Containers.FileBind.Update

  setup %{tenant: tenant} do
    device = device_fixture(tenant: tenant)
    container = container_fixture(tenant: tenant)
    file_mount = file_mount_fixture(tenant: tenant, container_id: container.id)

    container_deployment =
      container_deployment_fixture(
        tenant: tenant,
        device_id: device.id,
        container_id: container.id
      )

    fdr =
      manual_file_download_request_fixture(
        tenant: tenant,
        device_id: device.id,
        status: :completed
      )

    file_bind =
      FileBind
      |> Ash.Changeset.for_create(
        :create_fixture,
        %{
          container_deployment_id: container_deployment.id,
          device_id: device.id,
          file_mount_id: file_mount.id,
          file_download_request_id: fdr.id,
          file_name: "v1.conf",
          uploaded: false,
          state: :available
        },
        tenant: tenant
      )
      |> Ash.create!()

    %{file_bind: file_bind, device: device, fdr: fdr}
  end

  describe "fileBindUpdatesByFileBind subscription" do
    test "pushes create and status transition updates for matching fileBindId", %{
      socket: socket,
      tenant: tenant,
      file_bind: file_bind,
      device: device
    } do
      query = """
      subscription($fileBindId: ID!) {
        fileBindUpdatesByFileBind(fileBindId: $fileBindId) {
          created {
            id
            status
            fileName
          }
          updated {
            id
            status
            errorMessage
          }
        }
      }
      """

      encoded_bind_id = AshGraphql.Resource.encode_relay_id(file_bind)
      ref = push_doc(socket, query, variables: %{"fileBindId" => encoded_bind_id})
      assert_reply ref, :ok, %{subscriptionId: _}

      update_fdr =
        manual_file_download_request_fixture(
          tenant: tenant,
          device_id: device.id,
          file_name: "v2.conf"
        )

      update =
        Update
        |> Ash.Changeset.for_create(
          :create,
          %{
            file_bind_id: file_bind.id,
            file_download_request_id: update_fdr.id,
            status: :downloading
          },
          tenant: tenant
        )
        |> Ash.create!()

      assert_push "subscription:data", create_push
      assert_created("fileBindUpdatesByFileBind", created, create_push)
      assert created["status"] == "DOWNLOADING"
      assert created["fileName"] == "v2.conf"

      {:ok, moving} = Containers.mark_file_bind_update_as_moving(update, tenant: tenant)

      assert_push "subscription:data", moving_push
      assert_updated("fileBindUpdatesByFileBind", moving_data, moving_push)
      assert moving_data["status"] == "MOVING"

      {:ok, _} =
        Containers.fail_file_bind_update(moving, %{error_message: "disk full"}, tenant: tenant)

      assert_push "subscription:data", fail_push
      assert_updated("fileBindUpdatesByFileBind", fail_data, fail_push)
      assert fail_data["status"] == "FAILED"
      assert fail_data["errorMessage"] == "disk full"
    end

    test "does not push updates for a different fileBindId", %{
      socket: socket,
      tenant: tenant,
      file_bind: file_bind
    } do
      query = """
      subscription($fileBindId: ID!) {
        fileBindUpdatesByFileBind(fileBindId: $fileBindId) {
          created {
            id
            status
          }
        }
      }
      """

      other_id = AshGraphql.Resource.encode_relay_id(%FileBind{id: Ash.UUIDv7.generate()})
      ref = push_doc(socket, query, variables: %{"fileBindId" => other_id})
      assert_reply ref, :ok, %{subscriptionId: _}

      _update =
        Update
        |> Ash.Changeset.for_create(
          :create,
          %{file_bind_id: file_bind.id, status: :downloading},
          tenant: tenant
        )
        |> Ash.create!()

      refute_push "subscription:data", _push
    end
  end
end
