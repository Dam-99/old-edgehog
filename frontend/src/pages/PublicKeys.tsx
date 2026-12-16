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

import { Suspense, useCallback, useEffect, useMemo, useState } from "react";
import { Card } from "react-bootstrap";
import { ErrorBoundary } from "react-error-boundary";
import { FormattedMessage } from "react-intl";
import {
  ConnectionHandler,
  graphql,
  type PreloadedQuery,
  usePaginationFragment,
  usePreloadedQuery,
  useQueryLoader,
  useSubscription,
} from "react-relay";

import type { PublicKeys_getPublicKeys_Query } from "@/api/__generated__/PublicKeys_getPublicKeys_Query.graphql";
import type { PublicKeys_PaginationQuery } from "@/api/__generated__/PublicKeys_PaginationQuery.graphql";
import type { PublicKeys_PublicKeyCampaignsSubscription } from "@/api/__generated__/PublicKeys_PublicKeyCampaignsSubscription.graphql";
import type { PublicKeys_PublicKeysFragment$key } from "@/api/__generated__/PublicKeys_PublicKeysFragment.graphql";
import type { PublicKeys_PublicKeySubscription } from "@/api/__generated__/PublicKeys_PublicKeySubscription.graphql";

import PublicKeysTable from "@/components/security/public-keys-table/PublicKeysTable";
import Button from "@/components/ui/button/Button";
import Center from "@/components/ui/center/Center";
import Page from "@/components/ui/page/Page";
import Spinner from "@/components/ui/spinner/Spinner";
import { RECORDS_TO_LOAD_FIRST } from "@/constants";
import useRelayConnectionPagination from "@/hooks/useRelayConnectionPagination";
import { Link, Route } from "@/Navigation";

const GET_PUBLIC_KEYS_QUERY = graphql`
  query PublicKeys_getPublicKeys_Query(
    $first: Int
    $after: String
    $filter: PublicKeyFilterInput = {}
  ) {
    ...PublicKeys_PublicKeysFragment
  }
`;

/* eslint-disable relay/unused-fields */
const PUBLIC_KEYS_FRAGMENT = graphql`
  fragment PublicKeys_PublicKeysFragment on RootQueryType
  @refetchable(queryName: "PublicKeys_PaginationQuery") {
    publicKeys(first: $first, after: $after, filter: $filter)
      @connection(key: "PublicKeys_publicKeys") {
      edges {
        node {
          __typename
        }
      }
      ...PublicKeysTable_PublicKeyEdgeFragment
    }
  }
`;

const PUBLIC_KEY_SUBSCRIPTION = graphql`
  subscription PublicKeys_PublicKeySubscription {
    publicKey {
      created {
        id
        label
        fingerprint
        inDeletion
        hasActiveCampaign
      }
      updated {
        id
        label
        fingerprint
        inDeletion
        hasActiveCampaign
      }
      destroyed
    }
  }
`;

const PUBLIC_KEY_CAMPAIGNS_SUBSCRIPTION = graphql`
  subscription PublicKeys_PublicKeyCampaignsSubscription {
    publicKeyCampaigns {
      updated {
        id
        status
      }
    }
  }
`;

interface PublicKeysLayoutContainerProps {
  publicKeysData: PublicKeys_getPublicKeys_Query["response"];
  searchText: string | null;
  onSearchChange: (text: string) => void;
}

const PublicKeysLayoutContainer = ({
  publicKeysData,
  searchText,
  onSearchChange,
}: PublicKeysLayoutContainerProps) => {
  const { data, loadNext, hasNext, isLoadingNext, refetch } =
    usePaginationFragment<
      PublicKeys_PaginationQuery,
      PublicKeys_PublicKeysFragment$key
    >(PUBLIC_KEYS_FRAGMENT, publicKeysData);

  const normalizedSearchText = useMemo(
    () => (searchText ?? "").trim(),
    [searchText],
  );

  const connectionFilter = useMemo(() => {
    if (normalizedSearchText === "") {
      return { filter: {} };
    }

    return {
      filter: {
        or: [
          { label: { ilike: `%${normalizedSearchText}%` } },
          { fingerprint: { ilike: `%${normalizedSearchText}%` } },
        ],
      },
    };
  }, [normalizedSearchText]);

  useSubscription<PublicKeys_PublicKeySubscription>(
    useMemo(
      () => ({
        subscription: PUBLIC_KEY_SUBSCRIPTION,
        variables: {},
        updater: (store) => {
          const event = store.getRootField("publicKey");
          const created = event?.getLinkedRecord("created");

          if (created) {
            if (normalizedSearchText !== "") {
              const search = normalizedSearchText.toLowerCase();
              const label = String(
                created.getValue("label") ?? "",
              ).toLowerCase();
              const fingerprint = String(
                created.getValue("fingerprint") ?? "",
              ).toLowerCase();
              if (!label.includes(search) && !fingerprint.includes(search)) {
                return;
              }
            }

            const connection = ConnectionHandler.getConnection(
              store.getRoot(),
              "PublicKeys_publicKeys",
              connectionFilter,
            );
            if (!connection) return;

            const newId = created.getDataID();
            const edges = connection.getLinkedRecords("edges") ?? [];
            if (
              edges.some(
                (edge) => edge.getLinkedRecord("node")?.getDataID() === newId,
              )
            ) {
              return;
            }

            const edge = ConnectionHandler.createEdge(
              store,
              connection,
              created,
              "PublicKeyEdge",
            );
            ConnectionHandler.insertEdgeAfter(connection, edge);
          }

          const destroyedId = event?.getValue("destroyed");
          if (!destroyedId || typeof destroyedId !== "string") return;

          const connection = ConnectionHandler.getConnection(
            store.getRoot(),
            "PublicKeys_publicKeys",
            connectionFilter,
          );
          if (!connection) return;

          ConnectionHandler.deleteNode(connection, destroyedId);
        },
      }),
      [connectionFilter, normalizedSearchText],
    ),
  );

  useSubscription<PublicKeys_PublicKeyCampaignsSubscription>(
    useMemo(
      () => ({
        subscription: PUBLIC_KEY_CAMPAIGNS_SUBSCRIPTION,
        variables: {},
        onNext: (response) => {
          if (response?.publicKeyCampaigns?.updated?.status === "FINISHED") {
            refetch(
              { first: RECORDS_TO_LOAD_FIRST, ...connectionFilter },
              { fetchPolicy: "network-only" },
            );
          }
        },
      }),
      [connectionFilter, refetch],
    ),
  );

  const { onLoadMore } = useRelayConnectionPagination({
    hasNext,
    isLoadingNext,
    loadNext,
    refetch,
    searchText,
    buildFilter: (text) => {
      if (text === "") {
        return undefined;
      }

      return {
        or: [
          { label: { ilike: `%${text}%` } },
          { fingerprint: { ilike: `%${text}%` } },
        ],
      };
    },
  });

  const publicKeysRef = data?.publicKeys;

  if (!publicKeysRef) {
    return null;
  }

  return (
    <PublicKeysTable
      publicKeysRef={publicKeysRef}
      loading={isLoadingNext}
      onLoadMore={onLoadMore}
      searchText={searchText ?? ""}
      onSearchChange={onSearchChange}
    />
  );
};

interface PublicKeysContentProps {
  getPublicKeysQuery: PreloadedQuery<PublicKeys_getPublicKeys_Query>;
}

const PublicKeysContent = ({ getPublicKeysQuery }: PublicKeysContentProps) => {
  const [searchText, setSearchText] = useState<string | null>(null);
  const publicKeysData = usePreloadedQuery<PublicKeys_getPublicKeys_Query>(
    GET_PUBLIC_KEYS_QUERY,
    getPublicKeysQuery,
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.PublicKeys.title"
            defaultMessage="Public Keys"
          />
        }
      >
        <Button as={Link} route={Route.publicKeysNew}>
          <FormattedMessage
            id="pages.PublicKeys.createButton"
            defaultMessage="Create Public Key"
          />
        </Button>
      </Page.Header>
      <Page.Main>
        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
          <PublicKeysLayoutContainer
            publicKeysData={publicKeysData}
            searchText={searchText}
            onSearchChange={setSearchText}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

const PublicKeysPage = () => {
  const [getPublicKeysQuery, getPublicKeys] =
    useQueryLoader<PublicKeys_getPublicKeys_Query>(GET_PUBLIC_KEYS_QUERY);

  const fetchPublicKeys = useCallback(
    () =>
      getPublicKeys(
        { first: RECORDS_TO_LOAD_FIRST },
        { fetchPolicy: "store-and-network" },
      ),
    [getPublicKeys],
  );

  useEffect(fetchPublicKeys, [fetchPublicKeys]);

  return (
    <Suspense
      fallback={
        <Center data-testid="page-loading">
          <Spinner />
        </Center>
      }
    >
      <ErrorBoundary
        FallbackComponent={({ resetErrorBoundary }) => (
          <Center data-testid="page-error">
            <Page.LoadingError onRetry={resetErrorBoundary} />
          </Center>
        )}
        onReset={fetchPublicKeys}
      >
        {getPublicKeysQuery && (
          <PublicKeysContent getPublicKeysQuery={getPublicKeysQuery} />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default PublicKeysPage;
