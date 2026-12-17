// This file is part of Edgehog.
//
// Copyright 2025-2026 SECO Mind Srl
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

import {
  Suspense,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import {
  Badge,
  Button,
  Card,
  Col,
  OverlayTrigger,
  Row,
  Tooltip,
} from "react-bootstrap";
import Tree, { useTreeState } from "react-hyper-tree";
import { FormattedMessage, useIntl, type IntlShape } from "react-intl";
import {
  graphql,
  useFragment,
  useMutation,
  usePaginationFragment,
  useSubscription,
} from "react-relay";

import type { Deployment_getDeployment_Query$data } from "@/api/__generated__/Deployment_getDeployment_Query.graphql";
import type { DeploymentContainerDeploymentsPaginationQuery } from "@/api/__generated__/DeploymentContainerDeploymentsPaginationQuery.graphql";
import type {
  DeploymentDetails_containerDeployments$data,
  DeploymentDetails_containerDeployments$key,
} from "@/api/__generated__/DeploymentDetails_containerDeployments.graphql";
import type { DeploymentDetails_deviceMappingDeployments$key } from "@/api/__generated__/DeploymentDetails_deviceMappingDeployments.graphql";
import type { DeploymentDetails_deviceRequestDeployments$key } from "@/api/__generated__/DeploymentDetails_deviceRequestDeployments.graphql";
import type { DeploymentDetails_downloadFileBind_Mutation } from "@/api/__generated__/DeploymentDetails_downloadFileBind_Mutation.graphql";
import type { DeploymentDetails_events$key } from "@/api/__generated__/DeploymentDetails_events.graphql";
import type {
  DeploymentDetails_fileBinds$data,
  DeploymentDetails_fileBinds$key,
} from "@/api/__generated__/DeploymentDetails_fileBinds.graphql";
import type { DeploymentDetails_envFiles$key } from "@/api/__generated__/DeploymentDetails_envFiles.graphql";
import type { DeploymentDetails_secretRefDeployments$key } from "@/api/__generated__/DeploymentDetails_secretRefDeployments.graphql";
import type { DeploymentDetails_networkDeployments$key } from "@/api/__generated__/DeploymentDetails_networkDeployments.graphql";
import type { DeploymentDetails_networkOptions$key } from "@/api/__generated__/DeploymentDetails_networkOptions.graphql";
import type { DeploymentDetails_runtime$key } from "@/api/__generated__/DeploymentDetails_runtime.graphql";
import type {
  DeploymentDetails_releaseDeploymentEvents_Subscription,
  DeploymentDetails_releaseDeploymentEvents_Subscription$data,
} from "@/api/__generated__/DeploymentDetails_releaseDeploymentEvents_Subscription.graphql";
import type { DeploymentDetails_volumeDeployments$key } from "@/api/__generated__/DeploymentDetails_volumeDeployments.graphql";

import DeleteModal from "@/components/ui/delete-modal/DeleteModal";
import DeploymentActionButtons from "@/components/apps/deployments/deployment-action-buttons/DeploymentActionButtons";
import DeploymentEventsCard from "@/components/apps/deployments/deployment-events-card/DeploymentEventsCard";
import {
  normalizeUnionEvent,
  type Event,
} from "@/components/apps/deployments/deploymentResourceEvents";
import { parseDeploymentState } from "@/components/apps/deployments/deployment-state/DeploymentState";
import EditFileBindModal, {
  type EditableFileBind,
} from "@/components/apps/deployments/edit-file-bind-modal/EditFileBindModal";
import Icon, { type IconName } from "@/components/ui/icon/Icon";
import ResourceState from "@/components/apps/resource-state/ResourceState";
import Spinner from "@/components/ui/spinner/Spinner";
import { Link, Route } from "@/Navigation";
import FullHeightCard from "@/components/ui/full-height-card/FullHeightCard";
import UpgradeDeploymentModal from "@/components/apps/deployments/upgrade-deployment-modal/UpgradeDeploymentModal";
import UpgradeProgressBanner from "@/components/apps/deployments/upgrade-progress-banner/UpgradeProgressBanner";
import FileBindDownloadSubscriber, {
  type FileUploadRequestUpdate,
} from "./FileBindDownloadSubscriber";
import FileBindUpdateSubscriber from "./FileBindUpdateSubscriber";
import "./DeploymentDetails.scss";

const DOWNLOAD_FILE_BIND_MUTATION = graphql`
  mutation DeploymentDetails_downloadFileBind_Mutation(
    $input: DownloadFileBindInput!
  ) {
    downloadFileBind(input: $input) {
      result {
        id
        status
        progressPercentage
        getPresignedUrl
        responseCode
        responseMessage
      }
      errors {
        fields
        message
      }
    }
  }
`;

/* eslint-disable relay/unused-fields */
const DEPLOYMENT_DETAILS_EVENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_events on Deployment {
    id
    events {
      ...deploymentResourceEvents_eventFields @relay(mask: false)
    }
  }
`;

const DEPLOYMENT_DETAILS_CONTAINER_DEPLOYMENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_containerDeployments on Deployment
  @refetchable(queryName: "DeploymentContainerDeploymentsPaginationQuery") {
    containerDeployments(first: $first, after: $after)
      @connection(key: "DeploymentDetails_containerDeployments") {
      edges {
        node {
          id
          state
          isReady
          container {
            name
            image {
              reference
            }
          }
          imageDeployment {
            id
            state
            isReady
            verified
            image {
              id
              reference
            }
          }
          ...DeploymentDetails_deviceRequestDeployments
          ...DeploymentDetails_deviceMappingDeployments
          ...DeploymentDetails_networkDeployments
          ...DeploymentDetails_networkOptions
          ...DeploymentDetails_volumeDeployments
          ...DeploymentDetails_fileBinds
          ...DeploymentDetails_envFiles
          ...DeploymentDetails_secretRefDeployments
          ...DeploymentDetails_runtime
        }
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_RUNTIME_FRAGMENT = graphql`
  fragment DeploymentDetails_runtime on ContainerDeployment {
    id
    exitCode
    healthStatus
    healthFailedCount
    restartCount
    oomKilled
  }
`;

const DEPLOYMENT_DETAILS_FILE_BINDS_FRAGMENT = graphql`
  fragment DeploymentDetails_fileBinds on ContainerDeployment {
    id
    fileBinds {
      id
      fileName
      fileMode
      userId
      groupId
      state
      isReady
      fileMount {
        id
        mountpoint
      }
      fileDownloadRequest {
        id
        fileName
      }
      deviceFile {
        id
        pathOnDevice
      }
      latestUpdate {
        id
        status
        fileName
        errorMessage
        insertedAt
        updatedAt
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_ENV_FILES_FRAGMENT = graphql`
  fragment DeploymentDetails_envFiles on ContainerDeployment {
    id
    envFiles {
      id
      fileName
      state
      isReady
      fileDownloadRequest {
        id
        fileName
      }
      deviceFile {
        id
        pathOnDevice
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_SECRET_REF_DEPLOYMENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_secretRefDeployments on ContainerDeployment {
    id
    secretRefDeployments {
      id
      state
      isReady
      secretRef {
        id
        target
        secret {
          id
          name
        }
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_NETWORK_DEPLOYMENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_networkDeployments on ContainerDeployment {
    id
    networkDeployments(first: $first, after: $after) {
      edges {
        node {
          id
          state
          isReady
          network {
            id
            label
          }
        }
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_NETWORK_OPTIONS_FRAGMENT = graphql`
  fragment DeploymentDetails_networkOptions on ContainerDeployment {
    id
    networkOptions {
      id
      ipv4Address
      ipv6Address
      ipAddress
      ipPrefixLen
      globalIpv6Address
      globalIpv6PrefixLen
      macAddress
      gateway
      ipv6Gateway
      state
      isReady
      lastMessage
    }
  }
`;

const DEPLOYMENT_DETAILS_VOLUME_DEPLOYMENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_volumeDeployments on ContainerDeployment {
    id
    volumeDeployments(first: $first, after: $after) {
      edges {
        node {
          id
          state
          isReady
          volume {
            id
            label
          }
        }
      }
    }
  }
`;

const RELEASE_DEPLOYMENT_EVENTS_SUBSCRIPTION = graphql`
  subscription DeploymentDetails_releaseDeploymentEvents_Subscription(
    $id: ID!
  ) {
    releaseDeploymentEvents(id: $id) {
      __typename
      ... on DeploymentEvent {
        resourceId
        deploymentStatus: status
        message
        addInfo
        timestamp
      }
      ... on ContainerDeploymentEvent {
        resourceId
        containerStatus: status
        message
        addInfo
        timestamp
      }
      ... on ImageDeploymentEvent {
        resourceId
        imageStatus: status
        message
        addInfo
        timestamp
      }
      ... on VolumeDeploymentEvent {
        resourceId
        volumeStatus: status
        message
        addInfo
        timestamp
      }
      ... on NetworkDeploymentEvent {
        resourceId
        networkStatus: status
        message
        addInfo
        timestamp
      }
      ... on EnvFileEvent {
        resourceId
        envFileStatus: status
        message
        addInfo
        timestamp
      }
      ... on FileBindEvent {
        resourceId
        fileBindStatus: status
        message
        addInfo
        timestamp
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_DEVICE_MAPPING_DEPLOYMENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_deviceMappingDeployments on ContainerDeployment {
    id
    deviceMappingDeployments(first: $first, after: $after) {
      edges {
        node {
          id
          state
          isReady
          deviceMapping {
            id
            pathOnHost
            pathInContainer
            cgroupPermissions
          }
        }
      }
    }
  }
`;

const DEPLOYMENT_DETAILS_DEVICE_REQUEST_DEPLOYMENTS_FRAGMENT = graphql`
  fragment DeploymentDetails_deviceRequestDeployments on ContainerDeployment {
    id
    deviceRequestDeployments(first: $first, after: $after) {
      edges {
        node {
          id
          state
          isReady
          deviceRequest {
            id
            driver
            count
            deviceIds
            capabilities
            options
          }
        }
      }
    }
  }
`;

type Deployment = Deployment_getDeployment_Query$data["deployment"];

type FileBindNode = DeploymentDetails_fileBinds$data["fileBinds"][number];

type TreeNode = {
  id: string;
  name: string;
  detail?: string | null;
  type?: "node" | "leaf";
  state?: string | null;
  isReady?: boolean | null;
  verified?: boolean | null;
  fileBind?: FileBindNode;
  children?: TreeNode[];
  label?: string;
  value?: string | number;
  valueClassName?: string;
};

const buildSubTree = (
  prefix: string,
  category: string,
  nodes: readonly any[],
  labelExtractor: (node: any) => string,
  intlLabels: { title: string; empty: string; unnamed: string },
  detailExtractor?: (node: any) => string | null,
  fileBindExtractor?: (node: any) => FileBindNode | undefined,
): TreeNode => {
  const children: TreeNode[] =
    nodes.length > 0
      ? nodes.map((n) => ({
          id: `${prefix}-${category}-${n.id}`,
          name: labelExtractor(n) || intlLabels.unnamed,
          detail: detailExtractor ? detailExtractor(n) : null,
          type: "leaf",
          state: n.state,
          isReady: n.isReady,
          fileBind: fileBindExtractor ? fileBindExtractor(n) : undefined,
          children: [],
        }))
      : [
          {
            id: `${prefix}-${category}-none`,
            name: intlLabels.empty,
            type: "leaf",
            state: undefined,
            isReady: null,
            children: [],
          },
        ];

  return {
    id: `${prefix}-${category}-root`,
    name: intlLabels.title,
    type: "node",
    children,
  };
};
type FileBindDownloadStatus =
  "STARTING" | "PENDING" | "SENT" | "IN_PROGRESS" | "FAILED";

type FileBindDownloadState = {
  requestId: string | null;
  fileName: string;
  status: FileBindDownloadStatus;
  progressPercentage: number | null;
  errorMessage: string | null;
};

const isActiveDownloadStatus = (status: FileBindDownloadStatus): boolean =>
  status === "STARTING" ||
  status === "PENDING" ||
  status === "SENT" ||
  status === "IN_PROGRESS";

const getBasename = (path?: string | null): string | null => {
  if (!path) return null;
  const trimmed = path.replace(/\/+$/, "");
  const lastSegment = trimmed.split("/").pop();
  return lastSegment || null;
};

const resolveDownloadFileName = (fileBind: FileBindNode): string =>
  fileBind.fileDownloadRequest?.fileName ??
  getBasename(fileBind.deviceFile?.pathOnDevice) ??
  fileBind.fileName ??
  getBasename(fileBind.fileMount?.mountpoint) ??
  "file";

const triggerBrowserDownload = (downloadUrl: string, fileName: string) => {
  const anchor = document.createElement("a");
  anchor.href = downloadUrl;
  anchor.download = fileName;
  anchor.target = "_blank";
  anchor.rel = "noreferrer";
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
};

type FileBindActionButtonProps = {
  id: string;
  icon: IconName;
  label: string;
  tooltip: string;
  disabled?: boolean;
  onClick: () => void;
};

const FileBindActionButton = ({
  id,
  icon,
  label,
  tooltip,
  disabled = false,
  onClick,
}: FileBindActionButtonProps) => (
  <OverlayTrigger
    placement="top"
    overlay={<Tooltip id={id}>{tooltip}</Tooltip>}
  >
    <span className="d-inline-flex">
      <Button
        type="button"
        variant="transparent"
        size="sm"
        className="file-bind-action-btn"
        aria-label={label}
        disabled={disabled}
        onClick={(e) => {
          e.stopPropagation();
          onClick();
        }}
      >
        <Icon icon={icon} />
      </Button>
    </span>
  </OverlayTrigger>
);

type FileBindNodeActionsProps = {
  fileBind: FileBindNode;
  canMoveFile: boolean;
  canDownloadFile: boolean;
  isOnline: boolean;
  activeDownload?: FileBindDownloadState;
  onEditFileBind: (fileBind: EditableFileBind) => void;
  onDownloadFileBind: (fileBind: FileBindNode) => void;
  children: React.ReactNode;
};

const FileBindNodeActions = ({
  fileBind,
  canMoveFile,
  canDownloadFile,
  isOnline,
  activeDownload,
  onEditFileBind,
  onDownloadFileBind,
  children,
}: FileBindNodeActionsProps) => {
  const intl = useIntl();
  const updateStatus = fileBind.latestUpdate?.status;
  const isUpdating =
    updateStatus === "DOWNLOADING" || updateStatus === "MOVING";
  const isDownloading = Boolean(
    activeDownload && isActiveDownloadStatus(activeDownload.status),
  );
  const hasUpdateFailed = updateStatus === "FAILED";
  const hasDownloadFailed = activeDownload?.status === "FAILED";
  const showActions =
    fileBind.isReady === true && (canMoveFile || canDownloadFile);

  const isFileBindAvailable = fileBind.state.toLowerCase() === "available";
  const editDisabled = !isOnline || isUpdating || isDownloading;
  const downloadDisabled =
    !isOnline || !isFileBindAvailable || isUpdating || isDownloading;

  const editDisabledReason = isUpdating
    ? intl.formatMessage({
        id: "components.apps.deployments.deployment-details.DeploymentDetails.editFileBindUpdating",
        defaultMessage: "An update is already in progress for this file bind.",
      })
    : isDownloading
      ? intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadInProgress",
          defaultMessage:
            "A download is already in progress for this file bind.",
        })
      : !isOnline
        ? intl.formatMessage({
            id: "components.apps.deployments.deployment-details.DeploymentDetails.editFileBindOffline",
            defaultMessage: "Device is offline.",
          })
        : undefined;

  const downloadDisabledReason = isDownloading
    ? intl.formatMessage({
        id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadInProgress",
        defaultMessage: "A download is already in progress for this file bind.",
      })
    : isUpdating
      ? intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.editFileBindUpdating",
          defaultMessage:
            "An update is already in progress for this file bind.",
        })
      : !isOnline
        ? intl.formatMessage({
            id: "components.apps.deployments.deployment-details.DeploymentDetails.editFileBindOffline",
            defaultMessage: "Device is offline.",
          })
        : !isFileBindAvailable
          ? intl.formatMessage({
              id: "components.apps.deployments.deployment-details.DeploymentDetails.downloadFileBindUnavailable",
              defaultMessage: "File bind is not available on the device.",
            })
          : undefined;

  const failedMessage = hasDownloadFailed
    ? activeDownload?.errorMessage ||
      intl.formatMessage({
        id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadFailedDefault",
        defaultMessage: "Failed to download the file bind.",
      })
    : fileBind.latestUpdate?.errorMessage ||
      intl.formatMessage({
        id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindUpdateFailedDefault",
        defaultMessage: "The last file bind update failed.",
      });

  const showFailure =
    !isUpdating && !isDownloading && (hasDownloadFailed || hasUpdateFailed);

  const editLabel = intl.formatMessage({
    id: "components.apps.deployments.deployment-details.DeploymentDetails.editFileBind",
    defaultMessage: "Edit",
  });

  const downloadLabel = intl.formatMessage({
    id: "components.apps.deployments.deployment-details.DeploymentDetails.downloadFileBind",
    defaultMessage: "Download",
  });

  return (
    <>
      {showActions && (
        <span className="file-bind-actions d-inline-flex align-items-center gap-1 flex-shrink-0">
          {canMoveFile && (
            <FileBindActionButton
              id={`file-bind-edit-${fileBind.id}`}
              icon="edit"
              label={editLabel}
              tooltip={editDisabledReason ?? editLabel}
              disabled={editDisabled}
              onClick={() =>
                onEditFileBind({
                  id: fileBind.id,
                  fileName:
                    fileBind.fileDownloadRequest?.fileName ??
                    fileBind.deviceFile?.pathOnDevice ??
                    fileBind.fileName,
                  fileMode: fileBind.fileMode,
                  userId: fileBind.userId,
                  groupId: fileBind.groupId,
                  fileMount: fileBind.fileMount,
                })
              }
            />
          )}
          {canDownloadFile && (
            <FileBindActionButton
              id={`file-bind-download-${fileBind.id}`}
              icon="download"
              label={downloadLabel}
              tooltip={downloadDisabledReason ?? downloadLabel}
              disabled={downloadDisabled}
              onClick={() => onDownloadFileBind(fileBind)}
            />
          )}
        </span>
      )}

      <span className="ms-auto d-inline-flex align-items-center gap-2 flex-shrink-0">
        {(isUpdating || isDownloading) && (
          <span className="d-inline-flex align-items-center gap-1 small text-primary text-nowrap">
            <Spinner size="sm" />
            {isDownloading ? (
              activeDownload?.status === "IN_PROGRESS" &&
              activeDownload.progressPercentage != null ? (
                <FormattedMessage
                  id="components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadProgress"
                  defaultMessage="Downloading ({progress}%)"
                  values={{ progress: activeDownload.progressPercentage }}
                />
              ) : (
                <FormattedMessage
                  id="components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloading"
                  defaultMessage="Downloading"
                />
              )
            ) : updateStatus === "DOWNLOADING" ? (
              <FormattedMessage
                id="components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloading"
                defaultMessage="Downloading"
              />
            ) : (
              <FormattedMessage
                id="components.apps.deployments.deployment-details.DeploymentDetails.fileBindUpdating"
                defaultMessage="Updating"
              />
            )}
          </span>
        )}

        {showFailure && (
          <OverlayTrigger
            placement="top"
            overlay={
              <Tooltip id={`file-bind-error-${fileBind.id}`}>
                {failedMessage}
              </Tooltip>
            }
          >
            <span
              className="d-inline-flex align-items-center text-danger"
              role="status"
              aria-label={failedMessage}
              title={failedMessage}
            >
              <Icon icon="warning" />
            </span>
          </OverlayTrigger>
        )}

        {children}
      </span>
    </>
  );
};

const ImageVerificationBadge = ({ verified }: { verified: boolean }) => (
  <Badge
    bg={verified ? "success" : "warning"}
    text={verified ? undefined : "dark"}
    className="flex-shrink-0"
  >
    {verified ? (
      <FormattedMessage
        id="components.apps.deployments.deployment-details.DeploymentDetails.imageVerified"
        defaultMessage="Verified"
      />
    ) : (
      <FormattedMessage
        id="components.apps.deployments.deployment-details.DeploymentDetails.imageUnverified"
        defaultMessage="Unverified"
      />
    )}
  </Badge>
);

type ContainerDeploymentEdge = NonNullable<
  NonNullable<
    DeploymentDetails_containerDeployments$data["containerDeployments"]["edges"]
  >[number]
>;

type ImageDeploymentNode = NonNullable<
  ContainerDeploymentEdge["node"]
>["imageDeployment"];

interface ContainerDeploymentItemProps {
  index: number;
  containerFragmentKey: DeploymentDetails_networkDeployments$key &
    DeploymentDetails_networkOptions$key &
    DeploymentDetails_volumeDeployments$key &
    DeploymentDetails_deviceMappingDeployments$key &
    DeploymentDetails_deviceRequestDeployments$key &
    DeploymentDetails_fileBinds$key &
    DeploymentDetails_envFiles$key &
    DeploymentDetails_secretRefDeployments$key &
    DeploymentDetails_runtime$key;
  imageDeployment: ImageDeploymentNode;
  containerState: string;
  isReady: boolean | null;
  containerName?: string | null;
  canMoveFile: boolean;
  canDownloadFile: boolean;
  isOnline: boolean;
  fileBindDownloads: Record<string, FileBindDownloadState>;
  onEditFileBind: (fileBind: EditableFileBind) => void;
  onDownloadFileBind: (fileBind: FileBindNode) => void;
}

const STATUS_STYLE = "font-monospace fw-bold text-uppercase small";

const getHealthStatus = (
  status: string | null | undefined,
  intl: IntlShape,
) => {
  switch (status?.toLowerCase()) {
    case "healthy":
      return {
        value: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.healthStatus.healthy",
          defaultMessage: "Healthy",
        }),
        className: `${STATUS_STYLE} text-success`,
      };
    case "unhealthy":
      return {
        value: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.healthStatus.unhealthy",
          defaultMessage: "Unhealthy",
        }),
        className: `${STATUS_STYLE} text-danger`,
      };
    case "starting":
      return {
        value: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.healthStatus.starting",
          defaultMessage: "Starting",
        }),
        className: `${STATUS_STYLE} text-warning`,
      };
    case "none":
    default:
      return {
        value: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.healthStatus.notReported",
          defaultMessage: "Not reported",
        }),
        className: `${STATUS_STYLE} text-body-tertiary`,
      };
  }
};

const ContainerDeploymentItem = ({
  index,
  containerFragmentKey,
  imageDeployment,
  containerState,
  isReady,
  containerName,
  canMoveFile,
  canDownloadFile,
  isOnline,
  fileBindDownloads,
  onEditFileBind,
  onDownloadFileBind,
}: ContainerDeploymentItemProps) => {
  const intl = useIntl();
  const prefix = `container-${index}`;

  const fileBindsData = useFragment<DeploymentDetails_fileBinds$key>(
    DEPLOYMENT_DETAILS_FILE_BINDS_FRAGMENT,
    containerFragmentKey,
  );

  const envFilesData = useFragment<DeploymentDetails_envFiles$key>(
    DEPLOYMENT_DETAILS_ENV_FILES_FRAGMENT,
    containerFragmentKey,
  );

  const networkData = useFragment<DeploymentDetails_networkDeployments$key>(
    DEPLOYMENT_DETAILS_NETWORK_DEPLOYMENTS_FRAGMENT,
    containerFragmentKey,
  );

  const networkOptionsData = useFragment<DeploymentDetails_networkOptions$key>(
    DEPLOYMENT_DETAILS_NETWORK_OPTIONS_FRAGMENT,
    containerFragmentKey,
  );

  const volumeData = useFragment<DeploymentDetails_volumeDeployments$key>(
    DEPLOYMENT_DETAILS_VOLUME_DEPLOYMENTS_FRAGMENT,
    containerFragmentKey,
  );

  const deviceMappingData =
    useFragment<DeploymentDetails_deviceMappingDeployments$key>(
      DEPLOYMENT_DETAILS_DEVICE_MAPPING_DEPLOYMENTS_FRAGMENT,
      containerFragmentKey,
    );

  const deviceRequestData =
    useFragment<DeploymentDetails_deviceRequestDeployments$key>(
      DEPLOYMENT_DETAILS_DEVICE_REQUEST_DEPLOYMENTS_FRAGMENT,
      containerFragmentKey,
    );

  const runtimeData = useFragment<DeploymentDetails_runtime$key>(
    DEPLOYMENT_DETAILS_RUNTIME_FRAGMENT,
    containerFragmentKey,
  );

  const secretRefData = useFragment<DeploymentDetails_secretRefDeployments$key>(
    DEPLOYMENT_DETAILS_SECRET_REF_DEPLOYMENTS_FRAGMENT,
    containerFragmentKey,
  );

  const treeData: TreeNode[] = useMemo(() => {
    const unnamed = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.unnamed",
      defaultMessage: "Unnamed",
    });
    const empty = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.none",
      defaultMessage: "None",
    });

    const networkSubTree = buildSubTree(
      prefix,
      "network",
      networkData?.networkDeployments?.edges?.map((e) => e.node) ?? [],
      (n) => n.network?.label,
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.networks",
          defaultMessage: "Networks",
        }),
        empty,
        unnamed,
      },
    );

    const networkOptionsSubTree = buildSubTree(
      prefix,
      "network-option",
      networkOptionsData?.networkOptions ?? [],
      (option) => {
        const ipv4 =
          option.ipv4Address ||
          (option.ipAddress
            ? `${option.ipAddress}${
                option.ipPrefixLen != null ? `/${option.ipPrefixLen}` : ""
              }`
            : null);
        const ipv6 = option.globalIpv6Address
          ? `${option.globalIpv6Address}${
              option.globalIpv6PrefixLen != null
                ? `/${option.globalIpv6PrefixLen}`
                : ""
            }`
          : option.ipv6Address;

        return [ipv4, ipv6, option.macAddress].filter(Boolean).join(" · ");
      },
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.networkOptions",
          defaultMessage: "Network Options",
        }),
        empty,
        unnamed,
      },
      (option) =>
        [
          option.gateway ? `Gateway: ${option.gateway}` : null,
          option.ipv6Gateway ? `IPv6 gateway: ${option.ipv6Gateway}` : null,
          option.lastMessage,
        ]
          .filter(Boolean)
          .join(" · ") || null,
    );

    const volumeSubTree = buildSubTree(
      prefix,
      "volume",
      volumeData?.volumeDeployments?.edges?.map((e) => e.node) ?? [],
      (v) => v.volume?.label,
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.volumes",
          defaultMessage: "Volumes",
        }),
        empty,
        unnamed,
      },
    );

    const deviceMappingsSubTree = buildSubTree(
      prefix,
      "device-mapping",
      deviceMappingData?.deviceMappingDeployments?.edges?.map((e) => e.node) ??
        [],
      (d) =>
        `${d.deviceMapping?.pathOnHost}->${d.deviceMapping.pathInContainer}`,
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.deviceMappings",
          defaultMessage: "Device Mappings",
        }),
        empty,
        unnamed,
      },
    );

    const formatDeviceRequest = (request: {
      driver?: string | null;
      count?: number | null;
      deviceIds?: readonly string[] | null;
    }) => {
      const driver = request.driver || "Default runtime";

      if (request.deviceIds?.length) {
        return `${driver} → Device IDs: ${request.deviceIds.join(", ")}`;
      }

      if (request.count === -1) {
        return `${driver} → All devices`;
      }

      return `${driver} → ${request.count ?? 0} ${
        request.count === 1 ? "device" : "devices"
      }`;
    };

    const deviceRequestsSubTree = buildSubTree(
      prefix,
      "device-request",
      deviceRequestData?.deviceRequestDeployments?.edges?.map((e) => e.node) ??
        [],
      (d) => formatDeviceRequest(d.deviceRequest),
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.deviceRequests",
          defaultMessage: "Device Requests",
        }),
        empty,
        unnamed,
      },
    );

    const fileBindsSubTree = buildSubTree(
      prefix,
      "file-bind",
      fileBindsData?.fileBinds ?? [],
      (fb) =>
        fb.fileDownloadRequest?.fileName ??
        fb.deviceFile?.pathOnDevice ??
        fb.fileName ??
        unnamed,
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBinds",
          defaultMessage: "File Binds",
        }),
        empty,
        unnamed,
      },
      (fb) => fb.fileMount?.mountpoint ?? null,
      (fb) => fb,
    );

    const envFilesSubTree = buildSubTree(
      prefix,
      "env-file",
      envFilesData?.envFiles ?? [],
      (ef) => {
        return (
          ef.fileDownloadRequest?.fileName ??
          ef.deviceFile?.pathOnDevice ??
          ef.fileName ??
          unnamed
        );
      },
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.envFiles",
          defaultMessage: "Env Files",
        }),
        empty,
        unnamed,
      },
    );

    const secretsSubTree = buildSubTree(
      prefix,
      "secret",
      secretRefData?.secretRefDeployments ?? [],
      (srd) => srd.secretRef?.secret?.name || unnamed,
      {
        title: intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.secrets",
          defaultMessage: "Secrets",
        }),
        empty,
        unnamed,
      },
      (srd) => srd.secretRef?.target ?? null,
    );

    const imageTreeNode: TreeNode = {
      id: `${prefix}-image-${imageDeployment?.image?.id}`,
      name:
        imageDeployment?.image?.reference ||
        intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.unnamedImage",
          defaultMessage: "Unnamed image",
        }),
      type: "leaf",
      state: imageDeployment?.state,
      isReady: imageDeployment?.isReady ?? null,
      verified: imageDeployment?.verified ?? null,
      children: [],
    };

    const health = getHealthStatus(runtimeData?.healthStatus, intl);
    const failedChecks = runtimeData?.healthFailedCount ?? 0;
    const exitCode = runtimeData?.exitCode ?? 0;
    const restartCount = runtimeData?.restartCount ?? 0;
    const oomKilled = runtimeData?.oomKilled === true;

    const healthStatusLabel = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.healthStatus",
      defaultMessage: "Health status",
    });
    const failedChecksLabel = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.failedHealthChecks",
      defaultMessage: "Failed health checks",
    });
    const exitCodeLabel = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.exitCode",
      defaultMessage: "Exit code",
    });
    const restartCountLabel = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.restartCount",
      defaultMessage: "Restart count",
    });
    const outOfMemoryLabel = intl.formatMessage({
      id: "components.apps.deployments.deployment-details.DeploymentDetails.outOfMemory",
      defaultMessage: "Out of memory",
    });
    const outOfMemoryValue = oomKilled
      ? intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.outOfMemory.yes",
          defaultMessage: "Yes",
        })
      : intl.formatMessage({
          id: "components.apps.deployments.deployment-details.DeploymentDetails.outOfMemory.no",
          defaultMessage: "No",
        });

    const runtimeSubTree: TreeNode = {
      id: `${prefix}-runtime-root`,
      name: intl.formatMessage({
        id: "components.apps.deployments.deployment-details.DeploymentDetails.runtime",
        defaultMessage: "Runtime",
      }),
      type: "node",
      children: [
        {
          id: `${prefix}-runtime-health-status`,
          name: `${healthStatusLabel}: ${health.value}`,
          label: healthStatusLabel,
          value: health.value,
          valueClassName: health.className,
          type: "leaf",
          children: [],
        },
        {
          id: `${prefix}-runtime-failed-checks`,
          name: `${failedChecksLabel}: ${failedChecks}`,
          label: failedChecksLabel,
          value: failedChecks,
          valueClassName:
            failedChecks > 0 ? "text-danger" : "text-body-secondary",
          type: "leaf",
          children: [],
        },
        {
          id: `${prefix}-runtime-exit-code`,
          name: `${exitCodeLabel}: ${exitCode}`,
          label: exitCodeLabel,
          value: exitCode,
          valueClassName:
            exitCode !== 0 ? "text-danger" : "text-body-secondary",
          type: "leaf",
          children: [],
        },
        {
          id: `${prefix}-runtime-restart-count`,
          name: `${restartCountLabel}: ${restartCount}`,
          label: restartCountLabel,
          value: restartCount,
          valueClassName:
            restartCount === 0 ? "text-body-secondary" : undefined,
          type: "leaf",
          children: [],
        },
        {
          id: `${prefix}-runtime-oom-killed`,
          name: `${outOfMemoryLabel}: ${outOfMemoryValue}`,
          label: outOfMemoryLabel,
          value: outOfMemoryValue,
          valueClassName: `${STATUS_STYLE} ${
            oomKilled ? "text-danger" : "text-body-tertiary"
          }`,
          type: "leaf",
          children: [],
        },
      ],
    };

    return [
      {
        id: `${prefix}-root`,
        name:
          containerName ||
          intl.formatMessage(
            {
              id: "components.apps.deployments.deployment-details.DeploymentDetails.containerWithIndex",
              defaultMessage: "Container {index}",
            },
            { index: index + 1 },
          ),
        type: "node",
        state: containerState,
        isReady,
        children: [
          imageTreeNode,
          runtimeSubTree,
          deviceRequestsSubTree,
          deviceMappingsSubTree,
          volumeSubTree,
          networkSubTree,
          networkOptionsSubTree,
          fileBindsSubTree,
          envFilesSubTree,
          secretsSubTree,
        ],
      },
    ];
  }, [
    fileBindsData,
    envFilesData,
    secretRefData,
    networkData,
    networkOptionsData,
    volumeData,
    deviceMappingData,
    deviceRequestData,
    runtimeData,
    imageDeployment,
    containerState,
    isReady,
    index,
    prefix,
    intl,
    containerName,
  ]);

  const { required, handlers } = useTreeState({
    data: treeData,
    id: prefix,
  });

  useEffect(() => {
    const openNodeAndChildren = (nodes: TreeNode[]) => {
      if (!nodes) return;

      nodes.forEach((node) => {
        handlers.setOpen(node.id, false);
        if (node.children && node.children.length > 0) {
          openNodeAndChildren(node.children);
        }
      });
    };

    if (treeData && treeData.length > 0) {
      openNodeAndChildren(treeData);
    }
  }, [treeData, handlers]);

  const activeFileBindUpdateIds = useMemo(
    () =>
      (fileBindsData?.fileBinds ?? [])
        .filter(
          (fb) =>
            fb.latestUpdate?.status === "DOWNLOADING" ||
            fb.latestUpdate?.status === "MOVING",
        )
        .map((fb) => fb.id),
    [fileBindsData?.fileBinds],
  );

  return (
    <>
      {activeFileBindUpdateIds.map((fileBindId) => (
        <FileBindUpdateSubscriber key={fileBindId} fileBindId={fileBindId} />
      ))}

      <Tree
        {...required}
        {...handlers}
        renderNode={({ node, onToggle }) => {
          const {
            state,
            isReady: nodeIsReady,
            verified,
            name,
            detail,
            type,
            label,
            value,
            valueClassName,
            fileBind,
          } = (node.data ?? {}) as Partial<TreeNode>;
          const isNode = type === "node";

          return (
            <div
              className={`d-flex align-items-center gap-2 py-1 px-1 w-100${fileBind ? " file-bind-row" : ""}`}
              style={{ cursor: isNode ? "pointer" : "default" }}
              onClick={(e) => isNode && onToggle(e)}
            >
              {isNode && (
                <span
                  style={{
                    display: "inline-flex",
                    transition: "transform 0.2s ease-in-out",
                    transform: node.isOpened()
                      ? "rotate(0deg)"
                      : "rotate(-90deg)",
                  }}
                >
                  <Icon icon="caretDown" />
                </span>
              )}
              {label != null ? (
                <div
                  className="d-flex align-items-center justify-content-between flex-grow-1"
                  style={{ minWidth: 0 }}
                  title={name}
                >
                  <span className="text-truncate me-2">{label}</span>
                  <span
                    className={`text-truncate flex-shrink-0 ${valueClassName ?? ""}`.trim()}
                  >
                    {value}
                  </span>
                </div>
              ) : (
                <span
                  className={`${fileBind ? "" : "flex-grow-1 "}text-truncate${isNode ? " fw-bold" : ""}`}
                  style={{ minWidth: 0 }}
                  title={detail ? `${name}\n${detail}` : name}
                >
                  <span className="d-block text-truncate">{name}</span>
                  {detail && (
                    <span className="d-block text-truncate small text-body-secondary">
                      {detail}
                    </span>
                  )}
                </span>
              )}

              {verified != null && (
                <ImageVerificationBadge verified={verified} />
              )}

              {fileBind ? (
                <FileBindNodeActions
                  fileBind={fileBind}
                  canMoveFile={canMoveFile}
                  canDownloadFile={canDownloadFile}
                  isOnline={isOnline}
                  activeDownload={fileBindDownloads[fileBind.id]}
                  onEditFileBind={onEditFileBind}
                  onDownloadFileBind={onDownloadFileBind}
                >
                  <ResourceState state={state} isReady={nodeIsReady} />
                </FileBindNodeActions>
              ) : (
                <ResourceState state={state} isReady={nodeIsReady} />
              )}
            </div>
          );
        }}
      />
    </>
  );
};

type ActiveUpgrade = {
  targetDeploymentId: string;
  fromVersion: string;
  toVersion: string;
  isCompleted?: boolean;
  isInfoOnly?: boolean;
};

const getStoredUpgrade = (key: string | null): ActiveUpgrade | null => {
  if (!key) return null;
  try {
    const stored = localStorage.getItem(key);
    return stored ? JSON.parse(stored) : null;
  } catch {
    return null;
  }
};

const setStoredUpgrade = (key: string | null, value: ActiveUpgrade) => {
  if (!key) return;
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    //ignore
  }
};

const removeStoredUpgrade = (key: string | null) => {
  if (!key) return;
  try {
    localStorage.removeItem(key);
  } catch {
    //ignore
  }
};

type DeploymentDetailsProps = {
  deploymentRef: Deployment;
  isDeletingDeployment: boolean;
  setErrorFeedback: (errorMessages: React.ReactNode) => void;
  onStart: (id: string) => void;
  onStop: (id: string) => void;
  onRedeploy: (id: string) => void;
  onDelete: (id: string) => void;
};

const DeploymentDetails = ({
  deploymentRef,
  isDeletingDeployment,
  setErrorFeedback,
  onStart,
  onStop,
  onRedeploy,
  onDelete,
}: DeploymentDetailsProps) => {
  const eventsData = useFragment<DeploymentDetails_events$key>(
    DEPLOYMENT_DETAILS_EVENTS_FRAGMENT,
    deploymentRef,
  );

  const { data: containersData } = usePaginationFragment<
    DeploymentContainerDeploymentsPaginationQuery,
    DeploymentDetails_containerDeployments$key
  >(DEPLOYMENT_DETAILS_CONTAINER_DEPLOYMENTS_FRAGMENT, deploymentRef);

  const containerNodes = useMemo(
    () => containersData?.containerDeployments?.edges?.map((e) => e.node) ?? [],
    [containersData],
  );

  const {
    release,
    state,
    isReady = false,
    id: deploymentId,
  } = deploymentRef || {};

  const [liveEvents, setLiveEvents] = useState<Event[]>([]);

  const subscriptionConfig = useMemo(
    () => ({
      subscription: RELEASE_DEPLOYMENT_EVENTS_SUBSCRIPTION,
      variables: { id: deploymentId ?? "" },
      onNext: (
        response:
          | DeploymentDetails_releaseDeploymentEvents_Subscription$data
          | null
          | undefined,
      ) => {
        const newEvent = normalizeUnionEvent(response?.releaseDeploymentEvents);
        if (!newEvent) return;

        setLiveEvents((prev) => [newEvent, ...prev]);
      },
    }),
    [deploymentId],
  );

  useSubscription<DeploymentDetails_releaseDeploymentEvents_Subscription>(
    subscriptionConfig,
  );

  const events = useMemo(() => {
    const initialEvents: Event[] = [];
    for (const rawEvent of eventsData?.events ?? []) {
      const normalized = normalizeUnionEvent(rawEvent);
      if (normalized) {
        initialEvents.push(normalized);
      }
    }

    const seenEvents = new Set<string>();
    const uniqueEvents: Event[] = [];

    for (const event of [...liveEvents, ...initialEvents]) {
      const key = `${event.__typename}:${event.resourceId}:${event.status}:${event.timestamp ?? ""}:${event.message}:${(event.addInfo ?? []).join("\n")}`;
      if (!seenEvents.has(key)) {
        seenEvents.add(key);
        uniqueEvents.push(event);
      }
    }

    return uniqueEvents.sort((a, b) => {
      const timeA = a.timestamp ? new Date(a.timestamp).getTime() : 0;
      const timeB = b.timestamp ? new Date(b.timestamp).getTime() : 0;
      return timeB - timeA;
    });
  }, [eventsData, liveEvents]);

  const {
    application,
    version: releaseVersion,
    id: releaseId = "Unknown",
    hash: releaseHash,
    sourceRelease,
  } = release || {};

  const isOutdated = Boolean(
    sourceRelease?.hash && releaseHash && sourceRelease.hash !== releaseHash,
  );

  const { name: applicationName = "Unknown", id: applicationId = "Unknown" } =
    application || {};

  const deploymentState = parseDeploymentState(state ?? undefined);

  const storageKey = deploymentId
    ? `edgehog:active_upgrade:${deploymentId}`
    : null;

  const [activeUpgrade, setActiveUpgrade] = useState<ActiveUpgrade | null>(() =>
    getStoredUpgrade(storageKey),
  );

  const [isUpgradeCompleted, setIsUpgradeCompleted] = useState(() =>
    Boolean(activeUpgrade?.isCompleted),
  );
  const [isUpgradeFailed, setIsUpgradeFailed] = useState(false);

  const [prevDeploymentId, setPrevDeploymentId] = useState(deploymentId);
  if (prevDeploymentId !== deploymentId) {
    setPrevDeploymentId(deploymentId);
    const storedUpgrade = getStoredUpgrade(storageKey);
    setActiveUpgrade(storedUpgrade);
    setIsUpgradeCompleted(Boolean(storedUpgrade?.isCompleted));
    setIsUpgradeFailed(false);
  }

  const isTargetDeployment = Boolean(
    activeUpgrade && activeUpgrade.targetDeploymentId === deploymentId,
  );
  const shouldShowBanner = Boolean(activeUpgrade && !isTargetDeployment);

  const handleUpgradeSuccess = useCallback(
    ({
      newDeploymentId,
      targetVersion,
    }: {
      newDeploymentId: string;
      targetVersion: string;
    }) => {
      const newActiveUpgrade: ActiveUpgrade = {
        targetDeploymentId: newDeploymentId,
        fromVersion: releaseVersion ?? "",
        toVersion: targetVersion,
        isCompleted: false,
        isInfoOnly: false,
      };
      setActiveUpgrade(newActiveUpgrade);
      setIsUpgradeCompleted(false);
      setIsUpgradeFailed(false);
      setStoredUpgrade(storageKey, newActiveUpgrade);
    },
    [releaseVersion, storageKey],
  );

  const handleDismissUpgrade = useCallback(() => {
    setActiveUpgrade(null);
    setIsUpgradeCompleted(false);
    setIsUpgradeFailed(false);
    removeStoredUpgrade(storageKey);
  }, [storageKey]);

  const handleTargetNotFound = useCallback(() => {
    setIsUpgradeFailed(true);
    removeStoredUpgrade(storageKey);
  }, [storageKey]);

  const handleUpgradeComplete = useCallback(() => {
    setIsUpgradeCompleted(true);
    if (activeUpgrade && !activeUpgrade.isCompleted) {
      const updated: ActiveUpgrade = {
        ...activeUpgrade,
        isCompleted: true,
      };
      setActiveUpgrade(updated);
      setStoredUpgrade(storageKey, updated);
    }
  }, [activeUpgrade, storageKey]);

  const handleViewNewDeployment = useCallback(() => {
    if (activeUpgrade) {
      const updated: ActiveUpgrade = {
        ...activeUpgrade,
        isCompleted: true,
        isInfoOnly: true,
      };
      setStoredUpgrade(storageKey, updated);
    }
  }, [activeUpgrade, storageKey]);

  const intl = useIntl();
  const deviceId = deploymentRef?.device?.id ?? "";
  const isOnline = deploymentRef?.device?.online ?? false;
  const canMoveFile =
    deploymentRef?.device?.capabilities?.includes("FILE_TRANSFER_MOVE") ??
    false;
  const canDownloadFile = Boolean(
    deploymentRef?.device?.capabilities?.includes("FILE_TRANSFER_READ") &&
    deploymentRef?.device?.fileTransferCapabilities?.deviceToServer?.storage !=
      null,
  );
  const [showDeleteModal, setShowDeleteModal] = useState(false);
  const [showUpgradeModal, setShowUpgradeModal] = useState(false);
  const [editingFileBind, setEditingFileBind] =
    useState<EditableFileBind | null>(null);
  const [fileBindDownloads, setFileBindDownloads] = useState<
    Record<string, FileBindDownloadState>
  >({});

  const fileBindDownloadsRef = useRef(fileBindDownloads);
  const inFlightDownloadsRef = useRef<Set<string>>(new Set());
  const triggeredDownloadsRef = useRef<Set<string>>(new Set());

  const updateFileBindDownloads = useCallback(
    (
      updater: (
        prev: Record<string, FileBindDownloadState>,
      ) => Record<string, FileBindDownloadState>,
    ) => {
      const next = updater(fileBindDownloadsRef.current);
      fileBindDownloadsRef.current = next;
      setFileBindDownloads(next);
    },
    [],
  );

  const [commitDownloadFileBind] =
    useMutation<DeploymentDetails_downloadFileBind_Mutation>(
      DOWNLOAD_FILE_BIND_MUTATION,
    );

  const formatDownloadError = useCallback(
    (responseCode?: number | null, responseMessage?: string | null) => {
      if (responseMessage) {
        return responseCode != null
          ? intl.formatMessage(
              {
                id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadFailedWithCodeAndMessage",
                defaultMessage: "File download failed (code {code}): {message}",
              },
              { code: responseCode, message: responseMessage },
            )
          : responseMessage;
      }

      if (responseCode != null) {
        return intl.formatMessage(
          {
            id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadFailedWithCode",
            defaultMessage: "File download failed (code {code}).",
          },
          { code: responseCode },
        );
      }

      return intl.formatMessage({
        id: "components.apps.deployments.deployment-details.DeploymentDetails.fileBindDownloadFailedDefault",
        defaultMessage: "Failed to download the file bind.",
      });
    },
    [intl],
  );

  const applyFileUploadRequestState = useCallback(
    (
      fileBindId: string,
      fileName: string,
      request: FileUploadRequestUpdate,
    ) => {
      if (request.status === "COMPLETED") {
        inFlightDownloadsRef.current.delete(fileBindId);

        if (triggeredDownloadsRef.current.has(request.id)) {
          updateFileBindDownloads((prev) => {
            const next = { ...prev };
            delete next[fileBindId];
            return next;
          });
          return;
        }

        if (!request.getPresignedUrl) {
          updateFileBindDownloads((prev) => ({
            ...prev,
            [fileBindId]: {
              requestId: request.id,
              fileName,
              status: "FAILED",
              progressPercentage: null,
              errorMessage: formatDownloadError(),
            },
          }));
          return;
        }

        triggeredDownloadsRef.current.add(request.id);
        triggerBrowserDownload(request.getPresignedUrl, fileName);
        updateFileBindDownloads((prev) => {
          const next = { ...prev };
          delete next[fileBindId];
          return next;
        });
        return;
      }

      if (request.status === "FAILED") {
        inFlightDownloadsRef.current.delete(fileBindId);
        updateFileBindDownloads((prev) => ({
          ...prev,
          [fileBindId]: {
            requestId: request.id,
            fileName,
            status: "FAILED",
            progressPercentage: null,
            errorMessage: formatDownloadError(
              request.responseCode,
              request.responseMessage,
            ),
          },
        }));
        return;
      }

      const nextStatus: FileBindDownloadStatus =
        request.status === "IN_PROGRESS"
          ? "IN_PROGRESS"
          : request.status === "SENT"
            ? "SENT"
            : "PENDING";

      updateFileBindDownloads((prev) => ({
        ...prev,
        [fileBindId]: {
          requestId: request.id,
          fileName,
          status: nextStatus,
          progressPercentage: request.progressPercentage ?? null,
          errorMessage: null,
        },
      }));
    },
    [formatDownloadError, updateFileBindDownloads],
  );

  const handleDownloadFileBind = useCallback(
    (fileBind: FileBindNode) => {
      if (inFlightDownloadsRef.current.has(fileBind.id)) {
        return;
      }

      inFlightDownloadsRef.current.add(fileBind.id);
      const fileName = resolveDownloadFileName(fileBind);

      updateFileBindDownloads((prev) => ({
        ...prev,
        [fileBind.id]: {
          requestId: null,
          fileName,
          status: "STARTING",
          progressPercentage: null,
          errorMessage: null,
        },
      }));

      commitDownloadFileBind({
        variables: { input: { fileBindId: fileBind.id } },
        onCompleted: (data, errors) => {
          const allErrors = [
            ...(errors ?? []),
            ...(data?.downloadFileBind?.errors ?? []),
          ];

          if (allErrors.length > 0) {
            inFlightDownloadsRef.current.delete(fileBind.id);
            const message = allErrors
              .map(({ message: msg }) => msg)
              .filter(Boolean)
              .join(". ");

            updateFileBindDownloads((prev) => ({
              ...prev,
              [fileBind.id]: {
                requestId: null,
                fileName,
                status: "FAILED",
                progressPercentage: null,
                errorMessage: message || formatDownloadError(),
              },
            }));
            return;
          }

          const request = data?.downloadFileBind?.result;
          if (!request) {
            inFlightDownloadsRef.current.delete(fileBind.id);
            updateFileBindDownloads((prev) => ({
              ...prev,
              [fileBind.id]: {
                requestId: null,
                fileName,
                status: "FAILED",
                progressPercentage: null,
                errorMessage: formatDownloadError(),
              },
            }));
            return;
          }

          applyFileUploadRequestState(fileBind.id, fileName, request);
        },
        onError: (err) => {
          inFlightDownloadsRef.current.delete(fileBind.id);
          updateFileBindDownloads((prev) => ({
            ...prev,
            [fileBind.id]: {
              requestId: null,
              fileName,
              status: "FAILED",
              progressPercentage: null,
              errorMessage: err.message || formatDownloadError(),
            },
          }));
        },
      });
    },
    [
      applyFileUploadRequestState,
      commitDownloadFileBind,
      formatDownloadError,
      updateFileBindDownloads,
    ],
  );

  const handleFileUploadRequestUpdate = useCallback(
    (updated: FileUploadRequestUpdate) => {
      const match = Object.entries(fileBindDownloadsRef.current).find(
        ([, entry]) => entry.requestId === updated.id,
      );

      if (!match) {
        return;
      }

      const [fileBindId, entry] = match;
      applyFileUploadRequestState(fileBindId, entry.fileName, updated);
    },
    [applyFileUploadRequestState],
  );

  const hasActiveFileBindDownload = useMemo(
    () =>
      Object.values(fileBindDownloads).some((entry) =>
        isActiveDownloadStatus(entry.status),
      ),
    [fileBindDownloads],
  );

  const handleShowDeleteModal = useCallback(() => {
    setShowDeleteModal(true);
  }, []);

  const handleShowUpgradeModal = useCallback(() => {
    setShowUpgradeModal(true);
  }, []);

  return (
    <div className="d-flex flex-column h-100">
      <Card className="mb-4 flex-shrink-0">
        <Card.Body>
          <Row className="d-flex align-items-center justify-content-between flex-wrap">
            <Col
              className="d-flex flex-column flex-md-row align-items-md-center gap-4 ms-2"
              xs="auto"
            >
              <Link route={Route.application} params={{ applicationId }}>
                {applicationName}
              </Link>

              <Link
                route={Route.release}
                params={{
                  applicationId,
                  releaseId: sourceRelease?.id ?? releaseId,
                }}
              >
                <FormattedMessage
                  id="components.apps.deployments.deployment-details.DeploymentDetails.releaseVersion"
                  defaultMessage="v.{version}"
                  values={{ version: releaseVersion }}
                />
              </Link>

              {isOutdated && (
                <Badge bg="warning" text="dark">
                  <FormattedMessage
                    id="components.apps.deployments.deployment-details.DeploymentDetails.outdated"
                    defaultMessage="Outdated"
                  />
                </Badge>
              )}
            </Col>

            <Col
              xs="auto"
              className="d-flex justify-content-end me-2 mt-2 mt-md-0"
            >
              <DeploymentActionButtons
                state={deploymentState}
                isReady={isReady}
                isDeleting={deploymentState === "DELETING"}
                isUpgrading={Boolean(
                  shouldShowBanner &&
                  !isUpgradeCompleted &&
                  !isUpgradeFailed &&
                  !activeUpgrade?.isInfoOnly,
                )}
                onStart={() => deploymentId && onStart(deploymentId)}
                onStop={() => deploymentId && onStop(deploymentId)}
                onRedeploy={() => deploymentId && onRedeploy(deploymentId)}
                onUpgrade={handleShowUpgradeModal}
                onDelete={handleShowDeleteModal}
              />
            </Col>
          </Row>
        </Card.Body>
      </Card>
      {showDeleteModal && (
        <DeleteModal
          confirmText={applicationName || ""}
          onCancel={() => setShowDeleteModal(false)}
          onConfirm={() => {
            if (deploymentRef?.id) {
              onDelete(deploymentRef.id);
              handleDismissUpgrade();
            }
            setShowDeleteModal(false);
          }}
          isDeleting={isDeletingDeployment}
          title={
            <FormattedMessage
              id="components.apps.deployments.deployment-details.DeploymentDetails.deleteModal.title"
              defaultMessage="Delete Deployment"
            />
          }
        >
          <p>
            <FormattedMessage
              id="components.apps.deployments.deployment-details.DeploymentDetails.deleteModal.description"
              defaultMessage="This action cannot be undone. This will permanently delete the deployment."
            />
          </p>
          <p className="text-muted small">
            <FormattedMessage
              id="components.apps.deployments.deployment-details.DeploymentDetails.deleteModal.note"
              defaultMessage="Note: A deletion request will be sent to the device to start the deletion process. Please note that it may take some time for the request to be processed. This is expected behavior."
            />
          </p>
        </DeleteModal>
      )}
      {showUpgradeModal && deploymentRef && deploymentRef.id && (
        <Suspense fallback={null}>
          <UpgradeDeploymentModal
            open={showUpgradeModal}
            onToggleModal={setShowUpgradeModal}
            deploymentId={deploymentRef.id}
            deviceId={deviceId}
            applicationId={applicationId}
            applicationName={applicationName}
            currentVersion={releaseVersion ?? ""}
            sourceReleaseId={sourceRelease?.id}
            systemModelName={deploymentRef.device?.systemModel?.name}
            isOnline={isOnline}
            setErrorFeedback={setErrorFeedback}
            onUpgradeSuccess={handleUpgradeSuccess}
          />
        </Suspense>
      )}
      {shouldShowBanner && activeUpgrade && (
        <UpgradeProgressBanner
          targetDeploymentId={activeUpgrade.targetDeploymentId}
          currentDeploymentState={state}
          fromVersion={activeUpgrade.fromVersion}
          toVersion={activeUpgrade.toVersion}
          deviceId={deploymentRef?.device?.id ?? ""}
          isInfoOnly={Boolean(activeUpgrade.isInfoOnly)}
          onDismiss={handleDismissUpgrade}
          onViewNewDeployment={handleViewNewDeployment}
          onUpgradeComplete={handleUpgradeComplete}
          onUpgradeFailed={() => setIsUpgradeFailed(true)}
          onTargetNotFound={handleTargetNotFound}
        />
      )}
      {hasActiveFileBindDownload && deviceId && (
        <FileBindDownloadSubscriber
          deviceId={deviceId}
          onUpdate={handleFileUploadRequestUpdate}
        />
      )}
      {editingFileBind && deviceId && (
        <EditFileBindModal
          fileBind={editingFileBind}
          deviceId={deviceId}
          onCancel={() => setEditingFileBind(null)}
          onSuccess={() => {
            if (
              fileBindDownloadsRef.current[editingFileBind.id]?.status ===
              "FAILED"
            ) {
              updateFileBindDownloads((prev) => {
                const next = { ...prev };
                delete next[editingFileBind.id];
                return next;
              });
            }
            setEditingFileBind(null);
          }}
        />
      )}
      <div
        className="flex-md-fill"
        style={{
          minHeight: 0,
        }}
      >
        <Row className="align-items-stretch h-100">
          <FullHeightCard md={4} xs={12} className="h-100">
            <Card.Body className="d-flex flex-column overflow-auto me-3">
              {containerNodes.length === 0 ? (
                <div className="p-2">
                  <FormattedMessage
                    id="components.apps.deployments.deployment-details.DeploymentDetails.noContainers"
                    defaultMessage="No containers"
                  />
                </div>
              ) : (
                containerNodes.map((node, idx) => (
                  <ContainerDeploymentItem
                    key={node.id || idx}
                    index={idx}
                    containerFragmentKey={node}
                    imageDeployment={node.imageDeployment}
                    containerState={node.state || ""}
                    isReady={node.isReady}
                    containerName={node.container?.name}
                    canMoveFile={canMoveFile}
                    canDownloadFile={canDownloadFile}
                    isOnline={isOnline}
                    fileBindDownloads={fileBindDownloads}
                    onEditFileBind={setEditingFileBind}
                    onDownloadFileBind={handleDownloadFileBind}
                  />
                ))
              )}
            </Card.Body>
          </FullHeightCard>

          <DeploymentEventsCard events={events} className="h-100" />
        </Row>
      </div>
    </div>
  );
};

export default DeploymentDetails;
