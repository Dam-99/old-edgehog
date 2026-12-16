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

defmodule Edgehog.Containers.ImagePolicy.Changes.ValidatePublicKeyNotInDeletion do
  @moduledoc """
  Rejects creating or updating a `:signed_by` `ImagePolicy` when the referenced
  `PublicKey` is marked `in_deletion: true`, rolling back the transaction.
  """

  use Ash.Resource.Change

  alias Ash.Error.Changes.InvalidAttribute

  @impl Ash.Resource.Change
  def change(changeset, _opts, %{tenant: tenant}) do
    Ash.Changeset.after_action(changeset, fn _changeset, image_policy ->
      if is_nil(image_policy.public_key_id) do
        {:ok, image_policy}
      else
        check_public_key_not_in_deletion(image_policy, tenant)
      end
    end)
  end

  defp check_public_key_not_in_deletion(image_policy, tenant) do
    with {:ok, loaded} <- Ash.load(image_policy, :public_key_in_deletion, tenant: tenant) do
      if loaded.public_key_in_deletion do
        {:error,
         InvalidAttribute.exception(
           field: :public_key_id,
           message: "cannot reference a public key that is in deletion"
         )}
      else
        {:ok, image_policy}
      end
    end
  end
end
