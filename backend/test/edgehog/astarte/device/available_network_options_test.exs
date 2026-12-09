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

defmodule Edgehog.Astarte.Device.AvailableNetworkOptionsTest do
  use ExUnit.Case, async: true

  alias Edgehog.Astarte.Device.AvailableNetworkOptions
  alias Edgehog.Astarte.Device.AvailableNetworkOptions.NetworkOptionStatus

  describe "parse_data/1" do
    test "correctly parses AvailableNetworkOptions data" do
      id1 = Ash.UUID.generate()
      id2 = Ash.UUID.generate()

      data = %{
        id1 => %{
          "status" => "Present"
        },
        id2 => %{
          "status" => "Error"
        }
      }

      expected_1 = %NetworkOptionStatus{id: id1, status: :present}
      expected_2 = %NetworkOptionStatus{id: id2, status: :error}

      assert expected_1 in AvailableNetworkOptions.parse_data(data)
      assert expected_2 in AvailableNetworkOptions.parse_data(data)
    end
  end
end
