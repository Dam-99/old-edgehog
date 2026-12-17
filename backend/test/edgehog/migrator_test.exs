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

defmodule Edgehog.MigratorTest do
  use Edgehog.DataCase, async: true
  use Mimic

  import Edgehog.TenantsFixtures

  alias Edgehog.Migrator
  alias Edgehog.Secrets

  describe "run_tenants_migrations/0" do
    test "creates tenant kek for all tenants" do
      tenant1 = tenant_fixture()
      tenant2 = tenant_fixture()

      expected_slugs = [tenant1.slug, tenant2.slug]

      for slug <- expected_slugs do
        expect(Secrets, :create_tenant_kek, fn ^slug -> :ok end)
      end

      assert :ok = Migrator.run_tenants_migrations()
    end

    test "crashes in case of kek creation error" do
      tenant = tenant_fixture()

      expect(Secrets, :create_tenant_kek, fn slug ->
        assert slug == tenant.slug
        :error
      end)

      assert_raise MatchError, fn -> Migrator.run_tenants_migrations() end
    end

    test "returns ok when there are no tenants" do
      assert :ok = Migrator.run_tenants_migrations()
    end
  end
end
