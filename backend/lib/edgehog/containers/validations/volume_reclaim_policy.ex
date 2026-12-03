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

defmodule Edgehog.Containers.Validations.VolumeReclaimPolicy do
  @moduledoc """
  Validates that the volume has a reclaim policy of `Delete` before allowing deletion.
  If the reclaim policy is `Retain`, deletion is rejected.
  """

  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, context) do
    tenant = Map.get(context, :tenant, changeset.tenant)

    with {:ok, reclaim_policy} <- get_reclaim_policy(changeset.data, tenant) do
      case reclaim_policy do
        policy when policy in ["Delete", :Delete, :delete, "delete"] ->
          :ok

        policy when policy in ["Retain", :Retain, :retain, "retain"] ->
          {:error,
           message:
             "referenced volume reclaim policy is `retain`. the volume will be kept until an explicit volume request will be dispatched"}

        _other ->
          :ok
      end
    end
  end

  defp get_reclaim_policy(%Edgehog.Containers.Volume.Deployment{} = deployment, tenant) do
    case Ash.load(deployment, :volume, tenant: tenant) do
      {:ok, %{volume: %{reclaim_policy: reclaim_policy}}} -> {:ok, reclaim_policy}
      {:ok, %{volume: nil}} -> {:error, :volume_not_found}
      error -> error
    end
  end

  defp get_reclaim_policy(%Edgehog.Containers.Volume{reclaim_policy: reclaim_policy}, _tenant) do
    {:ok, reclaim_policy}
  end

  @impl Ash.Resource.Validation
  def batch_callbacks?(_changeset, _opts, _context), do: false

  @impl Ash.Resource.Validation
  def has_batch_validate?, do: false
end
