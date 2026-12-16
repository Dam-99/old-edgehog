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

defmodule Edgehog.Containers.Changes.StartPropertyCampaign do
  @moduledoc """
  Starts an automatic fleet-wide property campaign after a `PublicKey` or
  `ImagePolicy` action and optionally destroys the record immediately when the
  campaign finishes with zero target devices.
  """

  use Ash.Resource.Change

  alias Edgehog.Campaigns
  alias Edgehog.Containers
  alias Edgehog.Containers.ImagePolicy
  alias Edgehog.Containers.PublicKey

  @impl Ash.Resource.Change
  def change(changeset, opts, %{tenant: tenant}) do
    mechanism = Keyword.fetch!(opts, :mechanism)
    destroy_if_finished? = Keyword.get(opts, :destroy_if_finished?, false)

    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with {:ok, campaign} <- start_campaign(mechanism, record, tenant),
           :ok <- maybe_destroy_if_finished(destroy_if_finished?, campaign, record, tenant) do
        {:ok, record}
      end
    end)
  end

  defp start_campaign(mechanism, %PublicKey{} = public_key, tenant)
       when mechanism in [:public_key_add, :public_key_unset] do
    Campaigns.start_public_key_campaign(mechanism, public_key, tenant: tenant)
  end

  defp start_campaign(mechanism, %ImagePolicy{} = image_policy, tenant)
       when mechanism in [:image_policy_add, :image_policy_update, :image_policy_unset] do
    Campaigns.start_image_policy_campaign(mechanism, image_policy, tenant: tenant)
  end

  defp maybe_destroy_if_finished(true, %{status: :finished}, %PublicKey{} = public_key, tenant) do
    Containers.destroy_public_key(public_key, tenant: tenant)
  end

  defp maybe_destroy_if_finished(
         true,
         %{status: :finished},
         %ImagePolicy{} = image_policy,
         tenant
       ) do
    Containers.destroy_image_policy(image_policy, tenant: tenant)
  end

  defp maybe_destroy_if_finished(_destroy?, _campaign, _record, _tenant), do: :ok
end
