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
} from "react-relay/hooks";

import type { SecurityCampaigns_campaign_created_Subscription } from "@/api/__generated__/SecurityCampaigns_campaign_created_Subscription.graphql";
import type { SecurityCampaigns_campaign_updated_Subscription } from "@/api/__generated__/SecurityCampaigns_campaign_updated_Subscription.graphql";
import type { SecurityCampaigns_getCampaigns_Query } from "@/api/__generated__/SecurityCampaigns_getCampaigns_Query.graphql";
import type { SecurityCampaigns_PaginationQuery } from "@/api/__generated__/SecurityCampaigns_PaginationQuery.graphql";
import type { SecurityCampaigns_SecurityCampaignsFragment$key } from "@/api/__generated__/SecurityCampaigns_SecurityCampaignsFragment.graphql";

import SecurityCampaignsTable from "@/components/security/security-campaigns-table/SecurityCampaignsTable";
import Button from "@/components/ui/button/Button";
import Center from "@/components/ui/center/Center";
import Page from "@/components/ui/page/Page";
import Spinner from "@/components/ui/spinner/Spinner";
import { RECORDS_TO_LOAD_FIRST } from "@/constants";
import useRelayConnectionPagination from "@/hooks/useRelayConnectionPagination";
import { Link, Route } from "@/Navigation";

const GET_CAMPAIGNS_QUERY = graphql`
  query SecurityCampaigns_getCampaigns_Query(
    $first: Int
    $after: String
    $filter: CampaignFilterInput = {}
  ) {
    ...SecurityCampaigns_SecurityCampaignsFragment
  }
`;

/* eslint-disable relay/unused-fields */
const CAMPAIGNS_FRAGMENT = graphql`
  fragment SecurityCampaigns_SecurityCampaignsFragment on RootQueryType
  @refetchable(queryName: "SecurityCampaigns_PaginationQuery") {
    securityCampaigns(first: $first, after: $after, filter: $filter)
      @connection(key: "SecurityCampaigns_securityCampaigns") {
      edges {
        node {
          __typename
        }
      }
      ...SecurityCampaignsTable_CampaignEdgeFragment
    }
  }
`;

const CAMPAIGN_UPDATED_SUBSCRIPTION = graphql`
  subscription SecurityCampaigns_campaign_updated_Subscription {
    securityCampaigns {
      updated {
        id
        status
        outcome
        scheduledAtTimestamp
      }
    }
  }
`;

const CAMPAIGN_CREATED_SUBSCRIPTION = graphql`
  subscription SecurityCampaigns_campaign_created_Subscription {
    securityCampaigns {
      created {
        id
        name
        status
        outcome
        scheduledAtTimestamp
        channel {
          id
          name
        }
        campaignMechanism {
          __typename
          ... on PublicKeyAdd {
            publicKey {
              id
              fingerprint
            }
          }
          ... on PublicKeyUnset {
            publicKey {
              id
              fingerprint
            }
          }
          ... on ImagePolicyAdd {
            imagePolicy {
              id
              repository
            }
          }
          ... on ImagePolicyUpdate {
            imagePolicy {
              id
              repository
            }
          }
          ... on ImagePolicyUnset {
            imagePolicy {
              id
              repository
            }
          }
        }
      }
    }
  }
`;

interface SecurityCampaignsLayoutContainerProps {
  campaignsData: SecurityCampaigns_getCampaigns_Query["response"];
  searchText: string | null;
  onSearchChange: (text: string) => void;
}

const SecurityCampaignsLayoutContainer = ({
  campaignsData,
  searchText,
  onSearchChange,
}: SecurityCampaignsLayoutContainerProps) => {
  const { data, loadNext, hasNext, isLoadingNext, refetch } =
    usePaginationFragment<
      SecurityCampaigns_PaginationQuery,
      SecurityCampaigns_SecurityCampaignsFragment$key
    >(CAMPAIGNS_FRAGMENT, campaignsData);

  const normalizedSearchText = useMemo(
    () => (searchText ?? "").trim(),
    [searchText],
  );

  const connectionFilter = useMemo(() => {
    if (!normalizedSearchText) return { filter: {} };

    return {
      filter: {
        name: { ilike: `%${normalizedSearchText}%` },
      },
    };
  }, [normalizedSearchText]);

  useSubscription<SecurityCampaigns_campaign_updated_Subscription>(
    useMemo(
      () => ({
        subscription: CAMPAIGN_UPDATED_SUBSCRIPTION,
        variables: {},
      }),
      [],
    ),
  );

  useSubscription<SecurityCampaigns_campaign_created_Subscription>(
    useMemo(
      () => ({
        subscription: CAMPAIGN_CREATED_SUBSCRIPTION,
        variables: {},
        updater: (store) => {
          const event = store.getRootField("securityCampaigns");
          const created = event?.getLinkedRecord("created");
          if (!created) return;

          if (normalizedSearchText !== "") {
            const name = String(created.getValue("name") ?? "").toLowerCase();
            if (!name.includes(normalizedSearchText.toLowerCase())) {
              return;
            }
          }

          const connection = ConnectionHandler.getConnection(
            store.getRoot(),
            "SecurityCampaigns_securityCampaigns",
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
            "CampaignEdge",
          );
          ConnectionHandler.insertEdgeBefore(connection, edge);
        },
      }),
      [connectionFilter, normalizedSearchText],
    ),
  );

  const { onLoadMore } = useRelayConnectionPagination({
    hasNext,
    isLoadingNext,
    loadNext,
    refetch,
    searchText,
    buildFilter: (text) => {
      if (text === "") return undefined;
      return { name: { ilike: `%${text}%` } };
    },
  });

  const campaignsRef = data?.securityCampaigns;

  if (!campaignsRef) {
    return null;
  }

  return (
    <SecurityCampaignsTable
      campaignsRef={campaignsRef}
      loading={isLoadingNext}
      onLoadMore={onLoadMore}
      searchText={searchText ?? ""}
      onSearchChange={onSearchChange}
    />
  );
};

interface SecurityCampaignsContentProps {
  getCampaignsQuery: PreloadedQuery<SecurityCampaigns_getCampaigns_Query>;
}

const SecurityCampaignsContent = ({
  getCampaignsQuery,
}: SecurityCampaignsContentProps) => {
  const [searchText, setSearchText] = useState<string | null>(null);
  const campaignsData = usePreloadedQuery<SecurityCampaigns_getCampaigns_Query>(
    GET_CAMPAIGNS_QUERY,
    getCampaignsQuery,
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.SecurityCampaigns.title"
            defaultMessage="Security Campaigns"
          />
        }
      >
        <Button as={Link} route={Route.securityCampaignsNew}>
          <FormattedMessage
            id="pages.SecurityCampaigns.createButton"
            defaultMessage="Create Security Campaign"
          />
        </Button>
      </Page.Header>
      <Page.Main>
        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
          <SecurityCampaignsLayoutContainer
            campaignsData={campaignsData}
            searchText={searchText}
            onSearchChange={setSearchText}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

const SecurityCampaignsPage = () => {
  const [getCampaignsQuery, getCampaigns] =
    useQueryLoader<SecurityCampaigns_getCampaigns_Query>(GET_CAMPAIGNS_QUERY);

  const fetchCampaigns = useCallback(
    () =>
      getCampaigns(
        { first: RECORDS_TO_LOAD_FIRST },
        { fetchPolicy: "store-and-network" },
      ),
    [getCampaigns],
  );

  useEffect(fetchCampaigns, [fetchCampaigns]);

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
        onReset={fetchCampaigns}
      >
        {getCampaignsQuery && (
          <SecurityCampaignsContent getCampaignsQuery={getCampaignsQuery} />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default SecurityCampaignsPage;
