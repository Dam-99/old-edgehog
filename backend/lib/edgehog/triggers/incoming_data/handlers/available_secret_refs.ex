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

defmodule Edgehog.Triggers.IncomingData.Handlers.AvailableSecretRefs do
  @moduledoc """
  Handles status updates for secret references available on a device.
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Containers
  alias Edgehog.Devices

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, tenant: tenant} = context
    device = Devices.fetch_device_by_identity!(device_id, realm_id, tenant: tenant)

    case String.split(event.path, "/") do
      ["", secret_ref_id, "status"] ->
        handle_secret_ref_event(secret_ref_id, event.value, device, tenant)

      _ ->
        {:error, :invalid_event_path}
    end
  end

  defp handle_secret_ref_event(secret_ref_id, value, device, tenant) do
    secret_ref_deployment =
      Containers.fetch_secret_ref_deployment!(secret_ref_id, device.id, tenant: tenant)

    update_secret_ref(secret_ref_deployment, value, tenant)
  end

  defp update_secret_ref(secret_ref_deployment, nil, tenant) do
    Containers.destroy_secret_ref_deployment!(secret_ref_deployment, tenant: tenant)
    {:ok, secret_ref_deployment}
  end

  defp update_secret_ref(secret_ref_deployment, "Received", tenant) do
    Containers.mark_secret_ref_deployment_as_received(secret_ref_deployment, tenant: tenant)
  end

  defp update_secret_ref(secret_ref_deployment, "Missing", tenant) do
    Containers.mark_secret_ref_deployment_as_missing(secret_ref_deployment, tenant: tenant)
  end

  defp update_secret_ref(secret_ref_deployment, "Available", tenant) do
    Containers.mark_secret_ref_deployment_as_available(secret_ref_deployment, tenant: tenant)
  end

  defp update_secret_ref(secret_ref_deployment, "Error", tenant) do
    Containers.mark_secret_ref_deployment_as_errored(secret_ref_deployment, tenant: tenant)
  end

  defp update_secret_ref(_secret_ref_deployment, _value, _tenant) do
    {:error, :invalid_secret_ref_status}
  end
end
