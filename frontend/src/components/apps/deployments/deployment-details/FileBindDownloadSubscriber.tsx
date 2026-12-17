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

import { useEffect, useMemo, useRef } from "react";
import { graphql, useSubscription } from "react-relay/hooks";
import type { GraphQLSubscriptionConfig } from "relay-runtime";

import type {
  FileBindDownloadSubscriber_fileUploadRequestsByDevice_Subscription,
  FileBindDownloadSubscriber_fileUploadRequestsByDevice_Subscription$data,
} from "@/api/__generated__/FileBindDownloadSubscriber_fileUploadRequestsByDevice_Subscription.graphql";

const FILE_UPLOAD_REQUESTS_BY_DEVICE_SUBSCRIPTION = graphql`
  subscription FileBindDownloadSubscriber_fileUploadRequestsByDevice_Subscription(
    $deviceId: ID!
  ) {
    fileUploadRequestsByDevice(deviceId: $deviceId) {
      updated {
        id
        getPresignedUrl
        status
        progressPercentage
        responseCode
        responseMessage
      }
    }
  }
`;

export type FileUploadRequestUpdate = NonNullable<
  NonNullable<
    FileBindDownloadSubscriber_fileUploadRequestsByDevice_Subscription$data["fileUploadRequestsByDevice"]
  >["updated"]
>;

type FileBindDownloadSubscriberProps = {
  deviceId: string;
  onUpdate: (update: FileUploadRequestUpdate) => void;
};

const FileBindDownloadSubscriber = ({
  deviceId,
  onUpdate,
}: FileBindDownloadSubscriberProps) => {
  const onUpdateRef = useRef(onUpdate);

  useEffect(() => {
    onUpdateRef.current = onUpdate;
  }, [onUpdate]);

  const config = useMemo<
    GraphQLSubscriptionConfig<FileBindDownloadSubscriber_fileUploadRequestsByDevice_Subscription>
  >(
    () => ({
      subscription: FILE_UPLOAD_REQUESTS_BY_DEVICE_SUBSCRIPTION,
      variables: { deviceId },
      onNext: (response) => {
        const updated = response?.fileUploadRequestsByDevice?.updated;
        if (updated) {
          onUpdateRef.current(updated);
        }
      },
    }),
    [deviceId],
  );

  useSubscription(config);

  return null;
};

export default FileBindDownloadSubscriber;
