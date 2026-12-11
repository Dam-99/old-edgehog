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

defmodule Edgehog.Triggers.PathRemoved do
  @moduledoc false
  use Ash.Resource,
    data_layer: :embedded,
    extensions: [Ash.Astarte.Triggers.Resource]

  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableContainers
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableDeployments
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableDeviceMappings
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableDeviceRequests
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableEnvFiles
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableFileBinds
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableImages
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableNetworks
  alias Edgehog.Triggers.PathRemoved.Handlers.AvailableVolumes

  handlers do
    handler AvailableImages do
      filter interface: "io.edgehog.devicemanager.apps.AvailableImages"
    end

    handler AvailableNetworks do
      filter interface: "io.edgehog.devicemanager.apps.AvailableNetworks"
    end

    handler AvailableVolumes do
      filter interface: "io.edgehog.devicemanager.apps.AvailableVolumes"
    end

    handler AvailableDeviceMappings do
      filter interface: "io.edgehog.devicemanager.apps.AvailableDeviceMappings"
    end

    handler AvailableDeviceRequests do
      filter interface: "io.edgehog.devicemanager.apps.AvailableDeviceRequests"
    end

    handler AvailableFileBinds do
      filter interface: "io.edgehog.devicemanager.apps.AvailableFileBinds"
    end

    handler AvailableEnvFiles do
      filter interface: "io.edgehog.devicemanager.apps.AvailableEnvFiles"
    end

    handler AvailableContainers do
      filter interface: "io.edgehog.devicemanager.apps.AvailableContainers"
    end

    handler AvailableDeployments do
      filter interface: "io.edgehog.devicemanager.apps.AvailableDeployments"
    end
  end

  astarte do
    tag :path_removed
  end

  attributes do
    attribute :interface, :string do
      public? true
      allow_nil? false
    end

    attribute :path, :string do
      public? true
      allow_nil? false
    end
  end
end
