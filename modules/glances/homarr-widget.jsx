<Stack gap={8} p="xs">
  {status.all?.ok === false ? <Text c="red" size="xs">Glances unreachable</Text> : null}

  <Group justify="space-between" wrap="nowrap" align="center">
    <Stack gap={0}>
      <Text size="sm" fw={600}>{data.all?.system?.hostname ?? "…"}</Text>
      {[data.all?.uptime?.seconds].map((s) => (
        <Text key="up" size="xs" c="dimmed">{"up " + (s == null ? "…" : s >= 86400 ? (s - (s % 86400)) / 86400 + "d " + ((s % 86400) - (s % 3600)) / 3600 + "h" : (s - (s % 3600)) / 3600 + "h " + ((s % 3600) - (s % 60)) / 60 + "m")}</Text>
      ))}
      <Text size="xs" c="dimmed">{`${data.all?.processcount?.total ?? "…"} processes`}</Text>
      <Text size="xs" c="dimmed">{data.all?.system?.hr_name ?? ""}</Text>
      {(data.all?.fs?.data ?? [])
        .filter((f) => f.mnt_point === "/System/Volumes/Data" || (f.mnt_point ?? "").startsWith("/Volumes/"))
        .map((vol, i, all) => (
          <Text key={vol.mnt_point} size="xs" c="dimmed">
            {`${all.length > 1 ? (vol.mnt_point === "/System/Volumes/Data" ? "SSD" : vol.mnt_point.split("/").pop()) + ": " : ""}${vol.free >= 1e12 ? (vol.free / 1e12).toFixed(1) + " TB" : (vol.free / 1e9).toFixed(0) + " GB"} free of ${vol.size >= 1e12 ? (vol.size / 1e12).toFixed(1) + " TB" : (vol.size / 1e9).toFixed(0) + " GB"}`}
          </Text>
        ))}
    </Stack>
    <Group gap="sm" wrap="nowrap">
      <Stack gap={0} align="center">
        <RingProgress size={70} thickness={6} roundCaps
          sections={[{ value: data.all?.cpu?.total ?? 0, color: "blue" }]}
          label={<Text size="xs" ta="center">{data.all?.cpu?.total != null ? `${data.all.cpu.total.toFixed(0)}%` : "…"}</Text>} />
        <Text size="xs" c="dimmed">CPU</Text>
      </Stack>
      <Stack gap={0} align="center">
        <RingProgress size={70} thickness={6} roundCaps
          sections={[{ value: data.all?.mem?.percent ?? 0, color: "orange" }]}
          label={<Text size="xs" ta="center">{data.all?.mem?.percent != null ? `${data.all.mem.percent.toFixed(0)}%` : "…"}</Text>} />
        <Text size="xs" c="dimmed">MEM</Text>
      </Stack>
      {(data.all?.fs?.data ?? [])
        .filter((f) => f.mnt_point === "/System/Volumes/Data" || (f.mnt_point ?? "").startsWith("/Volumes/"))
        .map((vol, i, all) => (
          <Stack key={vol.mnt_point} gap={0} align="center">
            <RingProgress size={70} thickness={6} roundCaps
              sections={[{ value: ((vol.size - vol.free) / vol.size) * 100, color: (vol.size - vol.free) / vol.size > 0.9 ? "red" : "teal" }]}
              label={<Text size="xs" ta="center">{`${(((vol.size - vol.free) / vol.size) * 100).toFixed(0)}%`}</Text>} />
            <Text size="xs" c="dimmed">{all.length > 1 ? (vol.mnt_point === "/System/Volumes/Data" ? "SSD" : vol.mnt_point.split("/").pop()) : "DISK"}</Text>
          </Stack>
        ))}
    </Group>
  </Group>

  <Text size="xs" c="dimmed">{`CPU ${data.all?.cpu?.total ?? "…"}%`}</Text>
  <Sparkline h={56} curveType="monotone" fillOpacity={0.3} color="blue"
    data={data.cpu_hist?.series?.total ?? []} />

  <Text size="xs" c="dimmed">{`MEM ${data.all?.mem?.percent ?? "…"}%`}</Text>
  <Sparkline h={56} curveType="monotone" fillOpacity={0.3} color="red"
    data={data.mem_hist?.series?.percent ?? []} />

  {[(data.all?.network?.data ?? [])
      .filter((n) => (n.interface_name ?? "").startsWith("en"))
      .sort((a, b) => (b.bytes_recv_cumul ?? 0) + (b.bytes_sent_cumul ?? 0) - (a.bytes_recv_cumul ?? 0) - (a.bytes_sent_cumul ?? 0))
      .map((n) => n.interface_name)
      .concat(["en0"])
      .at(0)].map((nic) => (
    <SimpleGrid key={nic} cols={2} spacing="xs">
      {[{ dir: "recv", arrow: "↓" }, { dir: "sent", arrow: "↑" }].flatMap((d) =>
        [data.net_hist?.series?.["bytes_" + d.dir]?.[nic] ?? []].map((h) => (
          <Stack key={d.dir} gap={2}>
            <Text size="xs" c="dimmed">
              {h.length ? `${d.arrow} ${h[h.length - 1] >= 1048576 ? (h[h.length - 1] / 1048576).toFixed(1) + " MB/s" : (h[h.length - 1] / 1024).toFixed(1) + " KB/s"} (${nic})` : `${d.arrow} …`}
            </Text>
            <Sparkline h={54} curveType="monotone" fillOpacity={0.3} color="yellow" data={h} />
          </Stack>
        )))}
    </SimpleGrid>
  ))}
</Stack>
