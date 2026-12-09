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

defmodule Edgehog.Astarte.Device.CreateNetworkOptionsRequest do
  @moduledoc false
  @behaviour Edgehog.Astarte.Device.CreateNetworkOptionsRequest.Behaviour

  alias Astarte.Client.AppEngine
  alias Edgehog.Error

  @interface "io.edgehog.devicemanager.apps.CreateNetworkOptionsRequest"

  @impl Edgehog.Astarte.Device.CreateNetworkOptionsRequest.Behaviour
  def send_create_network_options_request(%AppEngine{} = client, device_id, request_data) do
    request_data =
      request_data
      |> Map.from_struct()
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()

    client
    |> AppEngine.Devices.send_datastream(
      device_id,
      @interface,
      "/networkOptions",
      request_data
    )
    |> Error.maybe_match_error(device_id, @interface)
  end
end
