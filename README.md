# VMware Health

[Open the live demo](https://raw.githack.com/orandobbins2/VMware-Health/7a8a7e04e1f66411f1d13a559dccd7f32bd04ea5/demo/VMware-Health.html)

**PowerShell 7.2+ · Virtual infrastructure analytics · Offline synthetic telemetry**

A VM can report high CPU demand without waiting for processor time. A datastore can be detached without being full. This project shows how distinguishing those conditions changes an infrastructure review.

![Synthetic infrastructure checklist](demo/Preview.png)

Extract and open **demo/VMware-Health.html** in a browser. No modules, VMware environment or sign-in required. The failing checklist is intentional. It describes generated infrastructure conditions.

### Reproduce an investigation

1. In **CPU analysis**, open vm-003. Compare its daily and weekly P95 load and normalized CPU Ready. Open vm-024 to compare high load with missing Ready evidence.
2. Change a failure threshold and choose **Compare**. Changed windows appear alongside their baseline result. Close the scenario by switching tabs. PowerShell output remains unchanged.
3. Under **Storage**, compare pool-01 with pool-04. The former has capacity pressure. The latter requires availability review.
4. In **Coverage**, investigate missing counters, unavailable guest inventories, system VMs and a deliberately stale mount exclusion. **Evidence** exports the filtered table.

### Run locally

~~~powershell
./Test.ps1
./Run.ps1
./Run.ps1 -Site Summit -VMs 240 -Seed 9 -Output ./second
~~~

Run from an extracted project root. The default output is **out/**. Use **-ShowAll** to include passing rows on the console. Each build replaces its generated reports in the chosen output directory. Edit the fictional site and threshold settings in [Policy.json](Policy.json). The regression tests use the shipped baseline. Keep the demo synthetic.

### Trace a result from input to dashboard

Run.ps1 reads all eight fictional snapshots by default. Select -Site Harbor for the original single-site walkthrough. The files contain observations. Health.ps1 evaluates exclusions, CPU and storage thresholds, and checklist totals. Render.ps1 embeds the report in a standalone HTML file. Browser comparisons stay temporary.

| File | Contents |
| --- | --- |
| Data/Datastores.json | Unique pool name, capacity and free space in GiB, availability |
| Data/Machines.json | VM name, processor count, pool reference, power and Tools state |
| Data/Disks.json | VM name and mount path, capacity and free space in GiB |
| Data/Performance.json | VM name and window joined by /, with seconds, CPU load percent and accumulated Ready milliseconds per interval |

A missing window represents unavailable usage. An empty ms array represents unavailable Ready counters. An error object represents a failed collection. The snapshot omits samples for originally excluded resources. Regenerate a scenario after removing exclusions if you need their counters.

Try this in PowerShell from the extracted project folder. Use a fresh destination for the copy.

~~~powershell
Copy-Item ./Data ./Trial -Recurse
# In Trial/Datastores.json change pool-01 FreeSpaceGB from 420 to 5000.
./Run.ps1 -DataPath ./Trial -Output ./trial-report
~~~

Open trial-report/VMware-Health.html. In Storage, pool-01 passes and the datastore finding count falls from three to two. The original demo remains available for comparison. Use fictional inputs only. The report embeds inventory and raw samples.

Supplying -VMs or -Seed generates a new single-site sample. Select a site explicitly or use the Harbor default. The bundled files include additional scenarios, so regeneration can differ from the saved snapshot.

### Method

- The [synthetic provider](SyntheticVMware.ps1) generates independent 24-hour and seven-day series with 288 and 336 samples respectively. These are separate synthetic rollups, so the daily series is not a subset of the weekly series. Time is in seconds relative to the snapshot.
- P95 uses the nearest rank. CPU Ready percent is ready milliseconds divided by interval milliseconds and vCPU count, multiplied by 100. The interval comes from the middle sorted timestamp gap, falling back to the normal rollup period for a lone sample.
- A CPU failure requires both percentiles at or above their failure limits. Either warning threshold triggers review. A missing Ready series cannot establish contention. P95 peaks need not coincide. These checks support investigation, not a resizing recommendation.
- Guest disk tests require both low percentage and low absolute free space. A detached datastore gets an availability warning before applying free-space checks. The guest-to-pool link is illustrative placement, not a measured dependency.
- Failure takes priority over collection errors. Errors yield Unknown ahead of warnings. A valid result survives partial missing data, while an entirely missing or excluded check is Unknown. CPU findings count each VM once even when both windows breach thresholds. ByVM.csv keeps the highest-load window and separately reports the combined severity.
- Console warning limits do not truncate [evidence](demo/Evidence.csv). The HTML contains raw sample arrays. Other exports include VM inventory, stage checklist, worst-window summary and unmatched exclusions. All names, placement, sample values, timings and demonstration policy examples are fictional or illustrative.

This  portfolio implementation replaces live collection with generated measurements. It does not connect to systems, import administrative tooling or contain production configuration.

### Consolidated monitoring

Run `./Run.ps1` for the fleet or `./Run.ps1 -Site Summit -Output ./summit` for one source. Environments.json maps eight synthetic sites to eight vCenters across eight fictional management domains. Domain identifies the management context, not guest OS domain membership. Data holds Harbor and the other seven snapshots live in named subfolders.

Each site runs its own policy and exclusions first. Consolidate.ps1 requires unique site and vCenter labels and prefixes resource names, placement links and telemetry keys with the site. This keeps identical local names distinct. For example, compare Harbor and Summit pool-01. The combined report is an offline snapshot with no polling. If an input is missing, rebuild after restoring it. No partial fleet report is generated.

Use Monitoring scope on any tab to filter by site. Select a site in the summary to narrow the investigation. CPU and guest findings in that summary count distinct affected VMs. The guest card counts volumes. Bay shows passing assessed resources with coverage gaps. Grove shows warnings. See Coverage for unobserved resources even when the overall status passes.

Checklist.csv contains combined results. EnvironmentChecks.csv contains per-site results. Inventory, Evidence and ByVM include environment, domain and vCenter. The browser checklist export includes the selected sites.
