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

defmodule Edgehog.Containers.Container.Deployment.Calculations.Ready do
  @moduledoc """
  Computes the readiness of a deployment.
  A deployment is ready when:
   - Its state is either `:started` or `:stopped`
   - All underlying container deployments are ready
  """

  use Ash.Resource.Calculation

  alias Ash.Resource.Calculation

  @ready_states [:received, :missing, :device_created, :stopped, :running]

  @impl Calculation
  def load(_query, _opts, _context),
    do: [
      state: [],
      image_deployment: :is_ready,
      volume_deployments: :is_ready,
      network_deployments: :is_ready,
      device_mapping_deployments: :is_ready,
      device_request_deployments: :is_ready,
      secret_deployments: :is_ready,
      secret_ref_deployments: :is_ready,
      file_binds: :is_ready,
      env_files: :is_ready,
      network_options: :is_ready
    ]

  @impl Calculation
  def calculate(deployments, _opts, _context) do
    Enum.map(deployments, &ready?/1)
  end

  defp ready?(deployment) do
    dependencies_ready? =
      Enum.all?(
        [
          deployment.volume_deployments,
          deployment.network_deployments,
          deployment.device_mapping_deployments,
          deployment.device_request_deployments,
          deployment.secret_deployments,
          deployment.secret_ref_deployments,
          deployment.file_binds,
          deployment.env_files,
          deployment.network_options
        ],
        fn deployments -> Enum.all?(deployments, & &1.is_ready) end
      )

    deployment.state in @ready_states and
      deployment.image_deployment.is_ready and
      dependencies_ready?
  end
end
