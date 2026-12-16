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

import type { ImagePolicies_getImagePolicies_Query } from "@/api/__generated__/ImagePolicies_getImagePolicies_Query.graphql";
import type { ImagePolicies_ImagePoliciesFragment$key } from "@/api/__generated__/ImagePolicies_ImagePoliciesFragment.graphql";
import type { ImagePolicies_ImagePolicyCampaignsSubscription } from "@/api/__generated__/ImagePolicies_ImagePolicyCampaignsSubscription.graphql";
import type { ImagePolicies_ImagePolicySubscription } from "@/api/__generated__/ImagePolicies_ImagePolicySubscription.graphql";
import type { ImagePolicies_PaginationQuery } from "@/api/__generated__/ImagePolicies_PaginationQuery.graphql";

import ImagePoliciesTable from "@/components/security/image-policies-table/ImagePoliciesTable";
import Button from "@/components/ui/button/Button";
import Center from "@/components/ui/center/Center";
import Page from "@/components/ui/page/Page";
import Spinner from "@/components/ui/spinner/Spinner";
import { RECORDS_TO_LOAD_FIRST } from "@/constants";
import useRelayConnectionPagination from "@/hooks/useRelayConnectionPagination";
import { Link, Route } from "@/Navigation";

const GET_IMAGE_POLICIES_QUERY = graphql`
  query ImagePolicies_getImagePolicies_Query(
    $first: Int
    $after: String
    $filter: ImagePolicyFilterInput = {}
  ) {
    ...ImagePolicies_ImagePoliciesFragment
  }
`;

/* eslint-disable relay/unused-fields */
const IMAGE_POLICIES_FRAGMENT = graphql`
  fragment ImagePolicies_ImagePoliciesFragment on RootQueryType
  @refetchable(queryName: "ImagePolicies_PaginationQuery") {
    imagePolicies(first: $first, after: $after, filter: $filter)
      @connection(key: "ImagePolicies_imagePolicies") {
      edges {
        node {
          __typename
        }
      }
      ...ImagePoliciesTable_ImagePolicyEdgeFragment
    }
  }
`;

const IMAGE_POLICY_SUBSCRIPTION = graphql`
  subscription ImagePolicies_ImagePolicySubscription {
    imagePolicy {
      created {
        id
        repository
        type
        inDeletion
        hasActiveCampaign
        publicKey {
          id
          fingerprint
        }
      }
      updated {
        id
        repository
        type
        inDeletion
        hasActiveCampaign
        publicKey {
          id
          fingerprint
        }
      }
      destroyed
    }
  }
`;

const IMAGE_POLICY_CAMPAIGNS_SUBSCRIPTION = graphql`
  subscription ImagePolicies_ImagePolicyCampaignsSubscription {
    imagePolicyCampaigns {
      updated {
        id
        status
      }
    }
  }
`;

interface ImagePoliciesLayoutContainerProps {
  imagePoliciesData: ImagePolicies_getImagePolicies_Query["response"];
  searchText: string | null;
  onSearchChange: (text: string) => void;
}

const ImagePoliciesLayoutContainer = ({
  imagePoliciesData,
  searchText,
  onSearchChange,
}: ImagePoliciesLayoutContainerProps) => {
  const { data, loadNext, hasNext, isLoadingNext, refetch } =
    usePaginationFragment<
      ImagePolicies_PaginationQuery,
      ImagePolicies_ImagePoliciesFragment$key
    >(IMAGE_POLICIES_FRAGMENT, imagePoliciesData);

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
        repository: { ilike: `%${normalizedSearchText}%` },
      },
    };
  }, [normalizedSearchText]);

  useSubscription<ImagePolicies_ImagePolicySubscription>(
    useMemo(
      () => ({
        subscription: IMAGE_POLICY_SUBSCRIPTION,
        variables: {},
        updater: (store) => {
          const event = store.getRootField("imagePolicy");
          const created = event?.getLinkedRecord("created");

          if (created) {
            if (normalizedSearchText !== "") {
              const search = normalizedSearchText.toLowerCase();
              const repo = String(
                created.getValue("repository") ?? "",
              ).toLowerCase();
              if (!repo.includes(search)) {
                return;
              }
            }

            const connection = ConnectionHandler.getConnection(
              store.getRoot(),
              "ImagePolicies_imagePolicies",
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
              "ImagePolicyEdge",
            );
            ConnectionHandler.insertEdgeAfter(connection, edge);
          }

          const destroyedId = event?.getValue("destroyed");
          if (!destroyedId || typeof destroyedId !== "string") return;

          const connection = ConnectionHandler.getConnection(
            store.getRoot(),
            "ImagePolicies_imagePolicies",
            connectionFilter,
          );
          if (!connection) return;

          ConnectionHandler.deleteNode(connection, destroyedId);
        },
      }),
      [connectionFilter, normalizedSearchText],
    ),
  );

  useSubscription<ImagePolicies_ImagePolicyCampaignsSubscription>(
    useMemo(
      () => ({
        subscription: IMAGE_POLICY_CAMPAIGNS_SUBSCRIPTION,
        variables: {},
        onNext: (response) => {
          if (response?.imagePolicyCampaigns?.updated?.status === "FINISHED") {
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
        repository: { ilike: `%${text}%` },
      };
    },
  });

  const imagePoliciesRef = data?.imagePolicies;

  if (!imagePoliciesRef) {
    return null;
  }

  return (
    <ImagePoliciesTable
      imagePoliciesRef={imagePoliciesRef}
      loading={isLoadingNext}
      onLoadMore={onLoadMore}
      searchText={searchText ?? ""}
      onSearchChange={onSearchChange}
    />
  );
};

interface ImagePoliciesContentProps {
  getImagePoliciesQuery: PreloadedQuery<ImagePolicies_getImagePolicies_Query>;
}

const ImagePoliciesContent = ({
  getImagePoliciesQuery,
}: ImagePoliciesContentProps) => {
  const [searchText, setSearchText] = useState<string | null>(null);
  const imagePoliciesData =
    usePreloadedQuery<ImagePolicies_getImagePolicies_Query>(
      GET_IMAGE_POLICIES_QUERY,
      getImagePoliciesQuery,
    );

  return (
    <Page>
      <Page.Header
        title={
          <FormattedMessage
            id="pages.ImagePolicies.title"
            defaultMessage="Image Policies"
          />
        }
      >
        <Button as={Link} route={Route.imagePoliciesNew}>
          <FormattedMessage
            id="pages.ImagePolicies.createButton"
            defaultMessage="Create Image Policy"
          />
        </Button>
      </Page.Header>
      <Page.Main>
        <Card className="gap-2 border-0 shadow-sm flex-grow-1 p-4">
          <ImagePoliciesLayoutContainer
            imagePoliciesData={imagePoliciesData}
            searchText={searchText}
            onSearchChange={setSearchText}
          />
        </Card>
      </Page.Main>
    </Page>
  );
};

const ImagePoliciesPage = () => {
  const [getImagePoliciesQuery, getImagePolicies] =
    useQueryLoader<ImagePolicies_getImagePolicies_Query>(
      GET_IMAGE_POLICIES_QUERY,
    );

  const fetchImagePolicies = useCallback(
    () =>
      getImagePolicies(
        { first: RECORDS_TO_LOAD_FIRST },
        { fetchPolicy: "store-and-network" },
      ),
    [getImagePolicies],
  );

  useEffect(fetchImagePolicies, [fetchImagePolicies]);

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
        onReset={fetchImagePolicies}
      >
        {getImagePoliciesQuery && (
          <ImagePoliciesContent getImagePoliciesQuery={getImagePoliciesQuery} />
        )}
      </ErrorBoundary>
    </Suspense>
  );
};

export default ImagePoliciesPage;
