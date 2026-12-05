/* eslint-disable @typescript-eslint/no-explicit-any */
"use client";

import { useMemo, useState } from "react";
import ProjectsRegister from "./projects-register";
import ExecutiveRiskAttention from "./executive-risk-attention";
import NotificationCentre from "./notification-centre";
import PortfolioTimeline from "./portfolio-timeline";
import ExecutiveLayout from "./executive-layout";
import ExecutiveFinancialPerformance from "./executive-financial-performance";
import ExecutiveFinancialGrants from "./executive-financial-grants";
import UserAdministration from "./user-administration";
import ExecutivePhases from "./executive-phases";
import ReportingConfiguration from "./reporting-configuration";
import PortfolioRegisters from "./portfolio-registers";
import ReportingSnapshots from "./reporting-snapshots";
import NotificationRules from "./notification-rules";
import WorkflowConfiguration from "./workflow-configuration";
import ExecutivePresentation from "./executive-presentation";

export type DashboardData = {
  profileName: string | null;
  profilePending: boolean;
  activeRoles: string[];
  hasPlatformAccess: boolean;
  projects: { id: string; project_code: string; name: string; lifecycle_status: string; start_date: string | null; target_end_date: string | null }[];
  projectsError: boolean;
  counts: { projects: number | null; milestones: number | null; changeRequests: number | null; deliverables: number | null; unreadNotifications: number | null };
  latestSnapshot: { id: string; generated_at: string; snapshot_status: string } | null;
};

const navigation = [
  { group: "WORKSPACE", items: [["Executive Overview", "◫"], ["Portfolio", "▦"], ["Projects Register", "▤"]] },
  { group: "DELIVERY CONTROL", items: [["Master Schedule", "⌁"], ["Payments & Risk Timeline", "⌗"], ["Change Requests", "↗"], ["Deliverables", "▧"], ["Milestones", "◆"]] },
  { group: "GOVERNANCE", items: [["Notification Centre", "♧"], ["Reports & Snapshots", "▥"], ["Configuration", "⚙"], ["Administration", "⌘"]] }
] as const;

const descriptions: Record<string, string> = {
  "Executive Overview": "A decision-ready view of portfolio performance, exceptions and management attention.",
  Portfolio: "Compare project health, delivery confidence and lifecycle distribution across the portfolio.",
  "Projects Register": "The controlled register of projects and their accountable owners.",
  "Master Schedule": "A consolidated timeline of activities, milestones and configured schedule layers.",
  "Payments & Risk Timeline": "A time-based view of financial events and risk exposure.",
  "Change Requests": "Assess, route, approve and track controlled changes to project commitments.",
  Deliverables: "Track submissions, reviews, resubmissions and explicit Project Manager acceptance.",
  Milestones: "Monitor milestone commitments, forecast dates and governed baseline changes.",
  "Notification Centre": "Review assigned notifications, required acknowledgements and escalations.",
  "Reports & Snapshots": "Access reporting cycles, immutable weekly snapshots and management exports.",
  Configuration: "Manage versioned reporting rules, KPI definitions, workflows and thresholds.",
  Administration: "Manage users, roles, access grants and platform-level controls."
};

function MetricCard({ label, value, note }: { label: string; value: number | null; note: string }) {
  return <article className="metric-card">
    <span className="metric-label">{label}</span>
    <strong className={value === null ? "metric-value unavailable" : "metric-value"}>{value === null ? "—" : value}</strong>
    <span className="metric-note">{note}</span>
  </article>;
}

export default function DashboardShell({ email, data }: { email: string; data: DashboardData }) {
  const [active, setActive] = useState("Executive Overview");
  const [present,setPresent]=useState(false);
  const initials = useMemo(() => email.slice(0, 1).toUpperCase(), [email]);
  const snapshotDate = data.latestSnapshot ? new Date(data.latestSnapshot.generated_at).toLocaleDateString() : null;

  if(present&&data.hasPlatformAccess)return <ExecutivePresentation projects={data.projects} onExit={()=>setPresent(false)}/>;
  return <div className="app-frame">
    <aside className="sidebar">
      <div className="sidebar-brand"><div className="brand-mark small">P</div><div><strong>PMO<span> / </span>COMMAND</strong><small>EXECUTIVE PORTFOLIO</small></div></div>
      <div className="workspace-switch"><span className="workspace-icon">◎</span><span><small>WORKSPACE</small><strong>Executive Portfolio</strong></span><span className="chevron">⌄</span></div>
      <nav className="primary-nav" aria-label="Primary navigation">
        {navigation.map(section => <div className="nav-section" key={section.group}><p className="nav-group-label">{section.group}</p>
          {section.items.map(([label, icon]) => <button key={label} className={active === label ? "nav-item active" : "nav-item"} disabled={!data.hasPlatformAccess} onClick={() => setActive(label)} aria-current={active === label ? "page" : undefined}>
            <span className="nav-icon">{icon}</span><span>{label}</span>{label === "Notification Centre" && data.counts.unreadNotifications !== null && data.counts.unreadNotifications > 0 && <i className="nav-dot" />}
          </button>)}
        </div>)}
      </nav>
      <div className="sidebar-bottom"><div className="system-status"><span className="status-indicator" />Supabase connected</div><div className="sidebar-version">PMO PLATFORM <span>v0.1 · FIRST RELEASE</span></div></div>
    </aside>

    <main className="main-area">
      <header className="topbar">
        <div className="breadcrumbs"><span>PMO Workspace</span><b>/</b><strong>{active}</strong></div>
        <div className="topbar-actions">{data.hasPlatformAccess&&<button type="button" className="secondary-button" onClick={()=>setPresent(true)}>Presentation Mode</button>}<button className="icon-button" aria-label="Search" title="Search">⌕</button><button className="icon-button notification-button" disabled={!data.hasPlatformAccess} aria-label="Notifications" title="Notifications" onClick={()=>setActive("Notification Centre")}>♧</button>
          <div className="profile-chip"><span className="avatar">{initials}</span><span className="profile-email">{data.profileName ?? email}</span></div>
          <form action="/auth/signout" method="post"><button className="signout-button" type="submit">Sign out</button></form>
        </div>
      </header>

      <div className="page-content">
        <div className="page-heading"><div><div className="eyebrow">PORTFOLIO INTELLIGENCE <span className="heading-divider">/</span> WEEKLY CONTROL</div><h1>{active}</h1><p>{descriptions[active]}</p></div>
          <div className="heading-meta"><span className="live-label"><i /> LIVE WORKSPACE</span><span className="as-of">Reporting snapshot <strong>{snapshotDate ?? "Not yet generated"}</strong></span></div>
        </div>
        {!data.hasPlatformAccess && <section className="setup-alert"><strong>Account access setup is incomplete.</strong><span>Your sign-in is valid, but no active PMO role/profile is assigned. A platform administrator must provision your user profile and role before project data becomes available. This is an access-control requirement, not a dashboard data issue.</span></section>}
        {!data.hasPlatformAccess ? null : active === "Executive Overview" ? <Overview data={data} onReports={()=>setActive("Reports & Snapshots")}/> : active === "Projects Register" ? <ProjectsRegister data={data} /> : active === "Notification Centre" ? <><NotificationCentre projects={data.projects}/>{data.activeRoles.includes("platform_admin")&&!data.profilePending&&<NotificationRules projects={data.projects}/>}</> : active === "Master Schedule" ? <PortfolioTimeline key="master" mode="master" projects={data.projects}/> : active === "Payments & Risk Timeline" ? <PortfolioTimeline key="payment-risk" mode="payment-risk" projects={data.projects}/> : active === "Configuration" ? <><ReportingConfiguration projects={data.projects} roles={data.activeRoles}/>{data.activeRoles.includes("platform_admin")&&!data.profilePending&&<WorkflowConfiguration projects={data.projects}/>}</> : active === "Administration" ? <>{data.activeRoles.includes("platform_admin")&&!data.profilePending&&<UserAdministration projects={data.projects}/>}<ExecutiveFinancialGrants projects={data.projects} admin={data.activeRoles.includes("platform_admin")&&!data.profilePending}/></> : (active==="Portfolio"||active==="Change Requests"||active==="Deliverables"||active==="Milestones") ? <PortfolioRegisters key={active} mode={active} data={data}/> : active === "Reports & Snapshots" ? <ReportingSnapshots projects={data.projects} admin={data.activeRoles.includes("platform_admin")&&!data.profilePending}/> : <SectionPlaceholder title={active} />}
        <footer className="page-footer"><span>EXECUTIVE PPM PLATFORM</span><span>Data visibility is governed by assigned role and project access.</span></footer>
      </div>
    </main>
  </div>;
}

function Overview({ data,onReports }: { data: DashboardData;onReports:()=>void }) {
  return <ExecutiveLayout admin={data.activeRoles.includes("platform_admin")&&!data.profilePending} widgets={{
    portfolio_summary:<>
      <section className="reporting-strip">
        <div><span className="strip-label">REPORTING PERIOD</span><strong>Current portfolio</strong><small>Weekly executive review</small></div>
        <div><span className="strip-label">SNAPSHOT STATUS</span><strong className="status-muted">{data.latestSnapshot?.snapshot_status ?? "Not generated"}</strong><small>{data.latestSnapshot ? "Latest visible portfolio snapshot" : "No historical reporting cycle is available yet"}</small></div>
        <div><span className="strip-label">PORTFOLIO COVERAGE</span><strong>{data.counts.projects===null?"Unavailable":data.counts.projects+" visible projects"}</strong><small>{data.projectsError?"Project register query needs attention":"Role-filtered live data"}</small></div>
        <div className="strip-action"><button className="secondary-button" onClick={onReports}>View snapshots <span>↗</span></button></div>
      </section>
      <div className="section-heading"><div><span className="section-kicker">01 / PERFORMANCE AT A GLANCE</span><h2>Portfolio indicators</h2></div><span className="section-context">Live data · Role-filtered</span></div>
      <section className="metric-grid">
        <MetricCard label="Projects in register" value={data.counts.projects} note="Visible project records"/>
        <MetricCard label="Milestones" value={data.counts.milestones} note="Visible milestone records"/>
        <MetricCard label="Open change requests" value={data.counts.changeRequests} note="Not closed, cancelled or rejected"/>
        <MetricCard label="Deliverables not accepted" value={data.counts.deliverables} note="PM acceptance is explicit"/>
        <MetricCard label="Unread notifications" value={data.counts.unreadNotifications} note="Assigned to your account"/>
      </section>
    </>,
    project_health:<section className="panel attention-panel"><div className="panel-heading"><div><span className="section-kicker">MANAGEMENT ATTENTION</span><h2>Items requiring attention</h2></div></div><ExecutiveRiskAttention projects={data.projects}/><p><small>Unread notifications: {data.counts.unreadNotifications??"Unavailable"}. Open Notification Centre to review assigned items.</small></p><div className="panel-footnote">No items does not imply that project health is Green.</div></section>,
    project_phase:<ExecutivePhases projects={data.projects} projectCount={data.counts.projects}/>,
    project_register:<section className="panel"><div className="panel-heading"><div><span className="section-kicker">DELIVERY CONFIDENCE</span><h2>Projects register</h2></div></div><div className="empty-table"><div className="empty-table-head"><span>PROJECT</span><span>CODE</span><span>STATUS</span><span>TARGET END</span></div>{data.projects.length?data.projects.slice(0,8).map(project=><div className="project-table-row" key={project.id}><strong>{project.name}</strong><span>{project.project_code}</span><span>{project.lifecycle_status}</span><span>{project.target_end_date??"Not set"}</span></div>):<div className="empty-table-body"><strong>{data.projectsError?"Project data is unavailable":"No project records are visible"}</strong><span>Missing data is not classified as Green.</span></div>}</div><div className="panel-footnote">Project visibility is restricted by project membership and global role.</div></section>,
    financial_performance:<ExecutiveFinancialPerformance projects={data.projects}/>,
    data_quality:<section className="governance-note"><span className="governance-icon">i</span><p><strong>Reporting integrity.</strong> KPI and health calculations must use approved configuration versions. Empty or incomplete source data is not treated as a positive status.</p></section>
  }}/>;
}

function SectionPlaceholder({ title }: { title: string }) {
  return <section className="module-placeholder"><div className="module-icon">⌘</div><span className="section-kicker">FIRST RELEASE · MODULE FOUNDATION</span><h2>{title}</h2>
    <p>This module is included in the approved first-release scope. Its data views and governed actions are being connected to the existing Supabase workflows.</p>
    <div className="module-status"><span className="status-indicator" />Navigation and workspace shell available <span className="module-separator">·</span> Operational module pending</div>
  </section>;
}
