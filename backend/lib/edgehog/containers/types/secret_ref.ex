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

defmodule Edgehog.Containers.Types.SecretRef do
  @moduledoc """
  Input type representing a secret ref.
  """

  use AshGraphql.Type

  use Ash.Type.NewType,
    subtype_of: :map,
    constraints: [
      fields: [
        secret_id: [
          type: :uuid,
          allow_nil?: false
        ],
        target: [
          type: :string,
          allow_nil?: true
        ],
        uid: [
          type: :integer,
          allow_nil?: true
        ],
        gid: [
          type: :integer,
          allow_nil?: true
        ],
        mode: [
          type: :integer,
          allow_nil?: true
        ]
      ]
    ]

  @impl AshGraphql.Type
  def graphql_input_type(_), do: :secret_ref_desc_input

  @impl AshGraphql.Type
  def graphql_type(_), do: :secret_ref_desc
end
