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
defmodule Edgehog.Triggers.PathRemoved.Handlers.AvailableDeviceRequests do
  @moduledoc """
  Available Device Requests handler
  """
  @behaviour Ash.Astarte.Triggers.HandlerBehavior

  alias Edgehog.Containers
  alias Edgehog.Devices

  @impl Ash.Astarte.Triggers.HandlerBehavior
  def handle_event(event, _opts, context) do
    %{realm_id: realm_id, device_id: device_id, tenant: tenant} = context

    device = Devices.fetch_device_by_identity!(device_id, realm_id, tenant: tenant)

    case String.split(event.path, "/") do
      ["", device_request_id, _] ->
        remove_device_request(device_request_id, device.id, tenant)

      _ ->
        {:error, :invalid_event_path}
    end
  end

  defp remove_device_request(device_request_id, device_id, tenant) do
    case Containers.fetch_device_request_deployment(device_request_id, device_id, tenant: tenant) do
      {:ok, device_request_deployment} ->
        Containers.destroy_device_request_deployment!(device_request_deployment,
          tenant: tenant
        )

        {:ok, device_request_deployment}

      _error ->
        :ok
    end
  end
end
