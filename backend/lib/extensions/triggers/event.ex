# This file is part of Edgehog.
#
# Copyright 2024, 2026 SECO Mind Srl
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

defmodule Ash.Astarte.Triggers.Event do
  @moduledoc """
  A trigger event.
  This is a type generated from the actual triggers registered in the application at compile time.
  """

  @triggers_domain Application.compile_env!(:edgehog, :triggers)
  Code.ensure_compiled!(@triggers_domain)

  domain_source = @triggers_domain.__info__(:compile)[:source]

  @external_resource domain_source
                     |> List.to_string()
                     |> Path.relative_to_cwd()

  @triggers @triggers_domain
            |> Ash.Astarte.Triggers.Domain.Info.triggers()
            |> Enum.map(fn trigger_entry ->
              module = Map.get(trigger_entry, :module)
              Code.ensure_compiled!(module)

              trigger_source = module.__info__(:compile)[:source]

              external_resource =
                trigger_source
                |> List.to_string()
                |> Path.relative_to_cwd()

              Module.put_attribute(__MODULE__, :external_resource, external_resource)

              type =
                module
                |> Ash.Astarte.Triggers.Resource.Info.astarte()
                |> List.first()
                |> Map.get(:tag)

              {type,
               [
                 type: module,
                 tag: :type,
                 tag_value: Atom.to_string(type),
                 cast_tag?: false
               ]}
            end)

  # credo:disable-for-next-line
  use Ash.Type.NewType,
    subtype_of: :union,
    constraints: [types: @triggers]
end
