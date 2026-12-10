// This file is part of Edgehog.
//
// Copyright 2026 SECO Mind Srl
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//    http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// SPDX-License-Identifier: Apache-2.0

import compact from "lodash/compact";
import { useMemo } from "react";
import { FormattedDate, FormattedMessage } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type {
  SecretsTable_SecretEdgeFragment$data,
  SecretsTable_SecretEdgeFragment$key,
} from "@/api/__generated__/SecretsTable_SecretEdgeFragment.graphql";

import { createColumnHelper } from "@/components/ui/table/Table";
import InfiniteTable from "@/components/ui/infinite-table/InfiniteTable";

// We use graphql fields below in columns configuration
/* eslint-disable relay/unused-fields */
const SECRETS_TABLE_FRAGMENT = graphql`
  fragment SecretsTable_SecretEdgeFragment on SecretConnection {
    edges {
      node {
        id
        name
        insertedAt
      }
    }
  }
`;

type TableRecord = NonNullable<
  NonNullable<SecretsTable_SecretEdgeFragment$data>["edges"]
>[number]["node"];

const columnHelper = createColumnHelper<TableRecord>();
const columns = [
  columnHelper.accessor("name", {
    header: () => (
      <FormattedMessage
        id="components.apps.containers.secrets-table.SecretsTable.name"
        defaultMessage="Name"
        description="Title for the Name column of the secrets table"
      />
    ),
    cell: ({ getValue }) => getValue(),
  }),
  columnHelper.accessor("insertedAt", {
    header: () => (
      <FormattedMessage
        id="components.apps.containers.secrets-table.SecretsTable.createdAt"
        defaultMessage="Created At"
        description="Title for the Created At column of the secrets table"
      />
    ),
    cell: ({ getValue }) => {
      const insertedAt = getValue();
      return (
        insertedAt && (
          <FormattedDate
            value={insertedAt}
            year="numeric"
            month="long"
            day="numeric"
            hour="numeric"
            minute="numeric"
          />
        )
      );
    },
  }),
];

type SecretsTableProps = {
  className?: string;
  secretsRef: SecretsTable_SecretEdgeFragment$key;
  loading?: boolean;
  onLoadMore?: () => void;
  onSearchChange?: (text: string) => void;
  searchText?: string;
};

const SecretsTable = ({
  className,
  secretsRef,
  loading = false,
  onLoadMore,
  onSearchChange,
  searchText,
}: SecretsTableProps) => {
  const secretsFragment = useFragment(
    SECRETS_TABLE_FRAGMENT,
    secretsRef || null,
  );

  const secrets = useMemo<TableRecord[]>(() => {
    return compact(secretsFragment?.edges?.map((e) => e?.node)) ?? [];
  }, [secretsFragment]);

  return (
    <InfiniteTable
      className={className}
      columns={columns}
      data={secrets}
      loading={loading}
      onLoadMore={onLoadMore}
      columnVisibilityKey="secrets-table"
      onSearchChange={onSearchChange}
      searchText={searchText}
    />
  );
};

export default SecretsTable;
