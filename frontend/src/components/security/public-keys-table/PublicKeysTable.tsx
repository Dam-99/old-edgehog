/*
 * This file is part of Edgehog.
 *
 * Copyright 2026 SECO Mind Srl
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * SPDX-License-Identifier: Apache-2.0
 */

import compact from "lodash/compact";
import { useMemo } from "react";
import { FormattedMessage } from "react-intl";
import { graphql, useFragment } from "react-relay/hooks";

import type {
  PublicKeysTable_PublicKeyEdgeFragment$data,
  PublicKeysTable_PublicKeyEdgeFragment$key,
} from "@/api/__generated__/PublicKeysTable_PublicKeyEdgeFragment.graphql";

import ResourceSyncBadge from "@/components/security/resource-sync-badge/ResourceSyncBadge";
import InfiniteTable from "@/components/ui/infinite-table/InfiniteTable";
import { createColumnHelper } from "@/components/ui/table/Table";
import { Link, Route } from "@/Navigation";

// We use graphql fields below in columns configuration
/* eslint-disable relay/unused-fields */
const PUBLIC_KEYS_TABLE_FRAGMENT = graphql`
  fragment PublicKeysTable_PublicKeyEdgeFragment on PublicKeyConnection {
    edges {
      node {
        id
        label
        fingerprint
        inDeletion
        hasActiveCampaign
      }
    }
  }
`;

type TableRecord = NonNullable<
  NonNullable<PublicKeysTable_PublicKeyEdgeFragment$data>["edges"]
>[number]["node"];

const columnHelper = createColumnHelper<TableRecord>();

const columns = [
  columnHelper.accessor("fingerprint", {
    header: () => (
      <FormattedMessage
        id="components.security.public-keys-table.PublicKeysTable.fingerprintTitle"
        defaultMessage="Fingerprint"
      />
    ),
    meta: {
      label: "Fingerprint",
      isPrimaryLink: true,
      getLink: (row, children) => (
        <Link
          route={Route.publicKeysEdit}
          params={{ publicKeyId: row.original.id }}
          className="row-link"
          aria-label="Edit public key"
          onClick={(e) => e.stopPropagation()}
        >
          {children}
        </Link>
      ),
    },
    cell: ({ getValue }) => {
      const value = getValue();
      const truncated =
        value.length > 20 ? `${value.slice(0, 16)}…${value.slice(-8)}` : value;
      return <code title={value}>{truncated}</code>;
    },
  }),
  columnHelper.accessor("label", {
    header: () => (
      <FormattedMessage
        id="components.security.public-keys-table.PublicKeysTable.labelTitle"
        defaultMessage="Label"
      />
    ),
    meta: {
      label: "Label",
    },
    cell: ({ getValue }) => getValue() || "—",
  }),
  columnHelper.display({
    id: "status",
    header: () => (
      <FormattedMessage
        id="components.security.public-keys-table.PublicKeysTable.statusTitle"
        defaultMessage="Status"
      />
    ),
    meta: {
      label: "Status",
    },
    cell: ({ row }) => (
      <ResourceSyncBadge
        inDeletion={row.original.inDeletion}
        hasActiveCampaign={row.original.hasActiveCampaign}
      />
    ),
  }),
];

type PublicKeysTableProps = {
  className?: string;
  publicKeysRef: PublicKeysTable_PublicKeyEdgeFragment$key;
  loading?: boolean;
  onLoadMore?: () => void;
  onSearchChange?: (text: string) => void;
  searchText?: string;
};

const PublicKeysTable = ({
  className,
  publicKeysRef,
  loading = false,
  onLoadMore,
  onSearchChange,
  searchText,
}: PublicKeysTableProps) => {
  const publicKeysFragment = useFragment(
    PUBLIC_KEYS_TABLE_FRAGMENT,
    publicKeysRef || null,
  );

  const publicKeys = useMemo<TableRecord[]>(() => {
    return compact(publicKeysFragment?.edges?.map((e) => e?.node)) ?? [];
  }, [publicKeysFragment]);

  return (
    <InfiniteTable
      className={className}
      columns={columns}
      data={publicKeys}
      loading={loading}
      onLoadMore={onLoadMore}
      columnVisibilityKey="publicKeys-table"
      onSearchChange={onSearchChange}
      searchText={searchText}
    />
  );
};

export default PublicKeysTable;
