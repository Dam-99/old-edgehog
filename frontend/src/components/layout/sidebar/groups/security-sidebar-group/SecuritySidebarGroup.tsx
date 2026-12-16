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

import { FormattedMessage } from "react-intl";

import SidebarItem from "@/components/layout/sidebar/sidebar-item/SidebarItem";
import SidebarGroup from "@/components/layout/sidebar/sidebar-group/SidebarGroup";
import { Route } from "@/Navigation";

type SecuritySidebarGroupProps = {
  collapsed: boolean;
};

const SecuritySidebarGroup = ({ collapsed }: SecuritySidebarGroupProps) => {
  return (
    <SidebarGroup
      eventKey="security"
      isCollapsed={collapsed}
      label={
        <FormattedMessage
          id="components.layout.sidebar.groups.security-sidebar-group.SecuritySidebarGroup.securityLabel"
          defaultMessage="Security"
        />
      }
      icon="security"
    >
      <SidebarItem
        label={
          <FormattedMessage
            id="components.layout.sidebar.groups.security-sidebar-group.SecuritySidebarGroup.allowedRegistriesLabel"
            defaultMessage="Allowed Registries"
          />
        }
        icon="allowedRegistries"
        route={Route.allowedRegistries}
        activeRoutes={[
          Route.allowedRegistries,
          Route.allowedRegistriesNew,
          Route.allowedRegistriesEdit,
        ]}
      />

      <SidebarItem
        label={
          <FormattedMessage
            id="components.layout.sidebar.groups.security-sidebar-group.SecuritySidebarGroup.publicKeysLabel"
            defaultMessage="Public Keys"
          />
        }
        icon="publicKeys"
        route={Route.publicKeys}
        activeRoutes={[
          Route.publicKeys,
          Route.publicKeysNew,
          Route.publicKeysEdit,
        ]}
      />

      <SidebarItem
        label={
          <FormattedMessage
            id="components.layout.sidebar.groups.security-sidebar-group.SecuritySidebarGroup.imagePoliciesLabel"
            defaultMessage="Image Policies"
          />
        }
        icon="imagePolicies"
        route={Route.imagePolicies}
        activeRoutes={[
          Route.imagePolicies,
          Route.imagePoliciesNew,
          Route.imagePoliciesEdit,
        ]}
      />

      <SidebarItem
        label={
          <FormattedMessage
            id="components.layout.sidebar.groups.security-sidebar-group.SecuritySidebarGroup.imageCredentialsLabel"
            defaultMessage="Image Credentials"
          />
        }
        icon="imageCredentials"
        route={Route.imageCredentials}
        activeRoutes={[
          Route.imageCredentials,
          Route.imageCredentialsNew,
          Route.imageCredentialsEdit,
        ]}
      />

      <SidebarItem
        label={
          <FormattedMessage
            id="components.layout.sidebar.groups.security-sidebar-group.SecuritySidebarGroup.securityCampaignsLabel"
            defaultMessage="Security Campaigns"
          />
        }
        icon="campaign"
        route={Route.securityCampaigns}
        activeRoutes={[
          Route.securityCampaigns,
          Route.securityCampaignsNew,
          Route.securityCampaignsEdit,
        ]}
      />
    </SidebarGroup>
  );
};

export type { SecuritySidebarGroupProps };
export default SecuritySidebarGroup;
