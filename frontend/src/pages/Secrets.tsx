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

import { Suspense, useCallback, useEffect, useState } from "react";
import { ErrorBoundary } from "react-error-boundary";
import { FormattedMessage } from "react-intl";
import type { PreloadedQuery } from "react-relay/hooks";
import {
  graphql,
  usePaginationFragment,
  usePreloadedQuery,
  useQueryLoader,
} from "react-relay/hooks";
import { Card } from "react-bootstrap";

import type { Secrets_getSecrets_Query } from "@/api/__generated__/Secrets_getSecrets_Query.graphql";
import { Secrets_SecretsFragment$key } from "@/api/__generated__/Secrets_SecretsFragment.graphql";
import { Secrets_PaginationQuery } from "@/api/__generated__/Secrets_PaginationQuery.graphql";

import Button from "@/components/ui/button/Button";
import Center from "@/components/ui/center/Center";
import SecretsTable from "@/components/apps/containers/secrets-table/SecretsTable";
import Page from "@/components/ui/page/Page";
import Spinner from "@/components/ui/spinner/Spinner";
import { RECORDS_TO_LOAD_FIRST } from "@/constants";
import useRelayConnectionPagination from "@/hooks/useRelayConnectionPagination";
import { Link, Route } from "@/Navigation";

const GET_SECRETS_QUERY = graphql`
  query Secrets_getSecrets_Query(
    $first: Int
    $after: String
    $filter: SecretFilterInput = {}
  ) {
    ...Secrets_SecretsFragment
  }
`;

/* eslint-disable relay/unused-fields */
const SECRETS_FRAGMENT = graphql`
  fragment Secrets_SecretsFragment on RootQueryType
  @refetchable(queryName: "Secrets_PaginationQuery") {
    secrets(first: $first, after: $after, filter: $filter)
      @connection(key: "Secrets_secrets") {
      edges {
        node {
          __typename
        }
      }
      ...SecretsTable_SecretEdgeFragment
    }
  }
`;

interface SecretsLayoutContainerProps {
  secretsData: Secrets_getSecrets_Query["response"];
  searchText: string | null;
  onSearchChange: (text: string) => void;
}
const SecretsLayoutContainer = ({
  secretsData,
  searchText,
  onSearchChange,
}: SecretsLayoutContainerProps) => {
  const { data, loadNext, hasNext, isLoadingNext, refetch } =
    usePaginationFragment<Secrets_PaginationQuery, Secrets_SecretsFragment$key>(
      SECRETS_FRAGMENT,
      secretsData,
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
        or: [{ name: { ilike: `%${text}%` } }],
      };
    },
  });

  const secretsRef = data?.secrets;

  if (!secretsRef) {
    return null;
  }

  return (
    <SecretsTable
      secretsRef={secretsRef}
      loading={isLoadingNext}
      onLoadMore={onLoadMore}
      searchText={searchText ?? ""}
      onSearchChange={onSearchChange}
    />
  );
};

interface SecretsContentProps {
  getSecretsQuery: PreloadedQuery<Secrets_getSecrets_Query>;
}

const SecretsContent = ({ getSecretsQuery }: SecretsContentProps) => {
  const [searchText, setSearchText] = useState<string | null>(null);

  const secretsData = usePreloadedQuery<Secrets_getSecrets_Query>(
    GET_SECRETS_QUERY,
    getSecretsQuery,
  );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage id="pages.Secrets.title" defaultMessage="Secrets" />
        }
      >
        <Button as={Link} route={Route.secretsNew}>
          <FormattedMessage
            id="pages.Secrets.createButton"
            defaultMessage="Create Secret"
          />
        </Button>
      </Page.Header>
      <Page.Main>
        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
          <SecretsLayoutContainer
            secretsData={secretsData}
            searchText={searchText}
            onSearchChange={setSearchText}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

const SecretsPage = () => {
  const [getSecretsQuery, getSecrets] =
    useQueryLoader<Secrets_getSecrets_Query>(GET_SECRETS_QUERY);

  const fetchSecrets = useCallback(
    () =>
      getSecrets(
        { first: RECORDS_TO_LOAD_FIRST },
        { fetchPolicy: "store-and-network" },
      ),
    [getSecrets],
  );

  useEffect(fetchSecrets, [fetchSecrets]);

  return (
    <Suspense
      fallback={
        <Center data-testid="page-loading">
          <Spinner />
        </Center>
      }
    >
      <ErrorBoundary
        FallbackComponent={(props) => (
          <Center data-testid="page-error">
            <Page.LoadingError onRetry={props.resetErrorBoundary} />
          </Center>
        )}
        onReset={fetchSecrets}
      >
        {getSecretsQuery && (
          <SecretsContent getSecretsQuery={getSecretsQuery} />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default SecretsPage;
