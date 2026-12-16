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

defmodule Edgehog.Campaigns.CampaignMechanism.ImagePolicyUpdate do
  @moduledoc """
  Defines the Image Policy Update Campaign Mechanism resource.

  This resource represents the configuration for updating an existing image
  verification policy across target devices via Astarte server-owned properties.
  """

  use Ash.Resource,
    extensions: [
      AshGraphql.Resource
    ],
    data_layer: :embedded

  alias Edgehog.Containers.ImagePolicy

  @derive {Jason.Encoder,
           only: [
             :type,
             :max_failure_percentage,
             :max_in_progress_operations,
             :request_retries,
             :request_timeout_seconds
           ]}

  resource do
    description """
    An object representing the properties of an Image Policy Update campaign mechanism.
    """
  end

  graphql do
    type :image_policy_update
  end

  attributes do
    attribute :type, :atom do
      description "The type of rollout."

      constraints one_of: [:image_policy_update]
      allow_nil? false
      default :image_policy_update
    end

    attribute :max_failure_percentage, :float do
      description """
      The maximum percentage of failures allowed over the number of total targets.
      If the failures exceed this threshold, the Campaign terminates with a failure.
      """

      public? true
      allow_nil? false
      constraints min: 0, max: 100
    end

    attribute :max_in_progress_operations, :integer do
      description """
      The maximum number of in-progress image policy update operations.
      """

      public? true
      allow_nil? false
      constraints min: 1
    end

    attribute :request_retries, :integer do
      description """
      The number of retry attempts before giving up on a target that does not acknowledge.
      """

      public? true
      allow_nil? false
      default 3
      constraints min: 0
    end

    attribute :request_timeout_seconds, :integer do
      description """
      The timeout (in seconds) before considering a pending request lost and retrying.
      """

      public? true
      allow_nil? false
      default 300
      constraints min: 30
    end
  end

  relationships do
    belongs_to :image_policy, ImagePolicy do
      description "The image policy to update on target devices."
      public? true
      attribute_type :uuid
    end
  end
end
