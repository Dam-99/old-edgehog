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

defmodule Edgehog.Campaigns.Campaign.Changes.BuildPropertyCampaign do
  @moduledoc """
  Populates `:name` and `:campaign_mechanism` on a `Campaign` changeset for
  automatic fleet-wide public key and image policy campaigns.
  """

  use Ash.Resource.Change

  alias Edgehog.Containers.ImagePolicy
  alias Edgehog.Containers.PublicKey

  @default_property_campaign_opts [
    max_failure_percentage: 100.0,
    max_in_progress_operations: 100,
    request_retries: 3,
    request_timeout_seconds: 300
  ]

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    with {:ok, mechanism_type} <- Ash.Changeset.fetch_argument(changeset, :mechanism_type),
         {:ok, target_attrs, label_or_repo} <- extract_target(changeset, mechanism_type) do
      defaults = property_campaign_defaults()
      name = auto_campaign_name(mechanism_type, label_or_repo)
      mechanism_attrs = Map.merge(defaults, Map.put(target_attrs, :type, mechanism_type))
      campaign_mechanism = %Ash.Union{type: mechanism_type, value: mechanism_attrs}

      changeset
      |> Ash.Changeset.change_attribute(:name, name)
      |> Ash.Changeset.change_attribute(:campaign_mechanism, campaign_mechanism)
    else
      _ -> changeset
    end
  end

  defp extract_target(changeset, mechanism_type)
       when mechanism_type in [:public_key_add, :public_key_unset] do
    case Ash.Changeset.fetch_argument(changeset, :public_key) do
      {:ok, %PublicKey{id: id, fingerprint: fingerprint}} ->
        {:ok, %{public_key_id: id}, fingerprint}

      _ ->
        :error
    end
  end

  defp extract_target(changeset, mechanism_type)
       when mechanism_type in [:image_policy_add, :image_policy_update, :image_policy_unset] do
    case Ash.Changeset.fetch_argument(changeset, :image_policy) do
      {:ok, %ImagePolicy{id: id, repository: repository}} ->
        {:ok, %{image_policy_id: id}, repository}

      _ ->
        :error
    end
  end

  defp extract_target(_changeset, _mechanism_type), do: :error

  defp property_campaign_defaults do
    configured = Application.get_env(:edgehog, :property_campaign_defaults, [])

    @default_property_campaign_opts
    |> Keyword.merge(configured)
    |> Map.new()
  end

  defp auto_campaign_name(:public_key_add, fingerprint), do: "Provision public key #{fingerprint}"
  defp auto_campaign_name(:public_key_unset, fingerprint), do: "Remove public key #{fingerprint}"
  defp auto_campaign_name(:image_policy_add, repo), do: "Provision image policy #{repo}"
  defp auto_campaign_name(:image_policy_update, repo), do: "Update image policy #{repo}"
  defp auto_campaign_name(:image_policy_unset, repo), do: "Remove image policy #{repo}"
end
