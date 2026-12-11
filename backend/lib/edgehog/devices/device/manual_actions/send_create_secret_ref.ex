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

defmodule Edgehog.Devices.Device.ManualActions.SendCreateSecretRef do
  @moduledoc false

  use Ash.Resource.ManualUpdate

  alias Edgehog.Astarte.Device.CreateSecretRefRequest
  alias Edgehog.Astarte.Device.CreateSecretRefRequest.RequestData

  @impl Ash.Resource.ManualUpdate
  def update(changeset, _opts, %{tenant: tenant}) do
    device = changeset.data

    with {:ok, deployment} <- Ash.Changeset.fetch_argument(changeset, :deployment),
         {:ok, secret_ref} <- Ash.Changeset.fetch_argument(changeset, :secret_ref),
         {:ok, secret_ref} <- Ash.load(secret_ref, [:container, :secret], tenant: tenant),
         {:ok, device} <- Ash.load(device, :appengine_client, tenant: tenant),
         data = %RequestData{
           id: secret_ref.id,
           deploymentId: deployment.id,
           containerId: secret_ref.container.id,
           secretId: secret_ref.secret.id,
           target: secret_ref.target,
           uid: secret_ref.uid,
           gid: secret_ref.gid,
           mode: secret_ref.mode
         },
         :ok <-
           CreateSecretRefRequest.send_create_secret_ref_request(
             device.appengine_client,
             device.device_id,
             data
           ) do
      {:ok, device}
    end
  end
end
