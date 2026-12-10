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

defmodule Edgehog.Astarte.Device.AvailableSecretRefs do
  @moduledoc false

  @behaviour Edgehog.Astarte.Device.AvailableSecretRefs.Behaviour

  alias Astarte.Client.AppEngine
  alias Edgehog.Astarte.Device.AvailableSecretRefs.SecretRefStatus

  @interface "io.edgehog.devicemanager.apps.AvailableSecretRefs"

  def get(%AppEngine{} = client, device_id) do
    with {:ok, %{"data" => data}} <-
           AppEngine.Devices.get_datastream_data(client, device_id, @interface) do
      secret_refs = Enum.map(data, &parse_available_secret_refs/1)

      {:ok, secret_refs}
    end
  end

  defp parse_available_secret_refs({secret_ref_id, properties}) do
    %SecretRefStatus{
      id: secret_ref_id,
      status: parse_status(properties["status"])
    }
  end

  defp parse_status("Received"), do: :received
  defp parse_status("Missing"), do: :missing
  defp parse_status("Available"), do: :available
  defp parse_status("Error"), do: :error
  defp parse_status(_), do: nil
end
