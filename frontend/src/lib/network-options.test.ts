/*
  This file is part of Edgehog.

  Copyright 2026 SECO Mind Srl

  Licensed under the Apache License, Version 2.0 (the "License");
  you may not use this file except in compliance with the License.
  You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

  Unless required by applicable law or agreed to in writing, software
  distributed under the License is distributed on an "AS IS" BASIS,
  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
  See the License for the specific language governing permissions and
  limitations under the License.

  SPDX-License-Identifier: Apache-2.0
*/

import { describe, expect, it } from "vitest";

import {
  areNetworkOptionFormsValid,
  emptyNetworkOptionFormData,
  getNetworkOptionFormErrors,
  networkOptionSpecFromFormData,
  networkOptionsFromFormData,
} from "./network-options";

describe("network options utility", () => {
  it("does not emit a spec for a disabled network option", () => {
    const option = emptyNetworkOptionFormData("network-id");

    expect(networkOptionSpecFromFormData(option)).toBeNull();
    expect(networkOptionsFromFormData([option])).toEqual([]);
    expect(areNetworkOptionFormsValid([option])).toBe(true);
  });

  it("converts enabled form values into a compact GraphQL spec", () => {
    const option = {
      ...emptyNetworkOptionFormData("network-id"),
      enabled: true,
      ipv4Address: " 192.168.1.2 ",
      ipv6Address: " 2001:db8::2 ",
      linkLocalIps: [" 169.254.1.1 ", " fe80::1 "],
      macAddress: " 02:42:ac:11:00:02 ",
      aliases: [" alias-1 ", "alias-2"],
      driverOptions: [
        { key: " com.docker.network.driver.mtu ", value: " 1500 " },
        { key: "", value: "" },
      ],
      ipPrefixLen: 24,
      gateway: " 192.168.1.1 ",
      globalIpv6PrefixLen: 64,
      dnsNames: [" web.local "],
    };

    expect(networkOptionSpecFromFormData(option)).toEqual({
      networkId: "network-id",
      ipv4Address: "192.168.1.2",
      ipv6Address: "2001:db8::2",
      linkLocalIps: ["169.254.1.1", "fe80::1"],
      macAddress: "02:42:ac:11:00:02",
      aliases: ["alias-1", "alias-2"],
      driverOptKeys: ["com.docker.network.driver.mtu"],
      driverOptValues: ["1500"],
      ipPrefixLen: 24,
      gateway: "192.168.1.1",
      globalIpv6PrefixLen: 64,
      dnsNames: ["web.local"],
    });
  });

  it("reports numeric range, integer, and incomplete driver option errors", () => {
    const invalidNumbersOption = {
      ...emptyNetworkOptionFormData("network-id"),
      enabled: true,
      ipPrefixLen: 33,
      globalIpv6PrefixLen: 129,
      gwPriority: 1.5,
    };

    expect(getNetworkOptionFormErrors(invalidNumbersOption)).toMatchObject({
      ipPrefixLen: expect.any(String),
      globalIpv6PrefixLen: expect.any(String),
      gwPriority: expect.any(String),
    });
    expect(areNetworkOptionFormsValid([invalidNumbersOption])).toBe(false);
    expect(networkOptionSpecFromFormData(invalidNumbersOption)).toBeNull();

    const incompleteDriverOption = {
      ...emptyNetworkOptionFormData("network-id"),
      enabled: true,
      driverOptions: [{ key: "key", value: "" }],
    };

    expect(getNetworkOptionFormErrors(incompleteDriverOption)).toMatchObject({
      driverOptions: expect.any(String),
    });
    expect(areNetworkOptionFormsValid([incompleteDriverOption])).toBe(false);
    expect(networkOptionSpecFromFormData(incompleteDriverOption)).toBeNull();
  });

  it("validates IPv4, IPv6, link-local IPs, MAC addresses, and DNS names", () => {
    const option = {
      ...emptyNetworkOptionFormData("network-id"),
      enabled: true,
      ipv4Address: "999.1.1.1",
      ipv6Address: "not-ipv6",
      linkLocalIps: ["not-an-ip"],
      macAddress: "invalid-mac",
      aliases: ["-bad-alias"],
      dnsNames: ["-bad-dns"],
    };

    expect(getNetworkOptionFormErrors(option)).toMatchObject({
      ipv4Address: "forms.validation.ipv4Address",
      ipv6Address: "forms.validation.ipv6Address",
      "linkLocalIps.0": "forms.validation.ipAddress",
      macAddress: "forms.validation.macAddress",
      "aliases.0": "forms.validation.dnsName",
      "dnsNames.0": "forms.validation.dnsName",
    });
    expect(areNetworkOptionFormsValid([option])).toBe(false);
    expect(networkOptionSpecFromFormData(option)).toBeNull();
  });
});
