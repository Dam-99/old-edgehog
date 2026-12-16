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

defmodule Edgehog.Containers.PublicKey.Validations.NoReferencingImagePolicies do
  @moduledoc """
  Rejects deletion of a `PublicKey` while any `ImagePolicy` still references it.
  """

  use Ash.Resource.Validation

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, %{tenant: tenant}) do
    with {:ok, public_key} <- Ash.load(changeset.data, :has_image_policies, tenant: tenant) do
      if public_key.has_image_policies do
        {:error,
         field: :id,
         message: "cannot delete public key while it is still referenced by image policies"}
      else
        :ok
      end
    end
  end
end
