export interface GroupRow {
  id: string;
  user_id: string;
  space_id: string;
  group_id: string;
  name: string;
  coordinator_device_id: string | null;
  lead_agent_id: string | null;
  membership_version: number;
  revision: number;
  last_seq: number;
  created_at: number;
  updated_at: number;
}

export interface MemberRow {
  id: string;
  user_id: string;
  group_id: string;
  agent_id: string;
  host_device_id: string;
  duty: string;
  joined_seq: number;
  membership_version: number;
  left_at: number | null;
}

export interface EventRow {
  id: number;
  user_id: string;
  group_id: string;
  seq: number;
  event_id: string;
  task_id: string | null;
  sender_kind: 'user' | 'agent' | 'system';
  sender_id: string;
  sender_device_id: string | null;
  kind: string;
  reply_to: string | null;
  command_id: string | null;
  membership_version: number;
  body: Record<string, unknown>;
  created_at: number;
}

export interface TaskRow {
  id: string;
  user_id: string;
  group_id: string;
  task_id: string;
  goal: string;
  acceptance: string;
  status: TaskStatus;
  assignee_agent_id: string | null;
  membership_version: number;
  epoch: number;
  revision: number;
  claimed_by_device_id: string | null;
  lease_expires_at: number | null;
  created_at: number;
  updated_at: number;
}

export type TaskStatus =
  | 'queued'
  | 'running'
  | 'waiting_grant'
  | 'waiting_device'
  | 'paused'
  | 'awaiting_review'
  | 'completed'
  | 'cancelled'
  | 'failed';

export type StepStatus = 'pending' | 'assigned' | 'running' | 'submitted' | 'completed' | 'failed' | 'cancelled';

export interface StepRow {
  id: string;
  user_id: string;
  group_id: string;
  task_id: string;
  step_id: string;
  epoch: number;
  attempt: number;
  assignee_agent_id: string;
  depends_on: string[];
  status: StepStatus;
  deadline_at: number | null;
  lease_expires_at: number | null;
  claimed_by_device_id: string | null;
  result: Record<string, unknown>;
}

export interface ArtifactRow {
  id: string;
  user_id: string;
  group_id: string;
  task_id: string | null;
  artifact_id: string;
  version: number;
  parent_version: number | null;
  title: string;
  content_hash: string;
  uri: string;
  citations: unknown[];
  open_issues: unknown[];
  status: 'draft' | 'submitted' | 'accepted' | 'changes_requested';
}

export interface DeviceRow {
  id: string;
  user_id: string;
  name: string;
  cert_sha256: string;
  revoked_at: number | null;
}

export interface AgentRow {
  id: string;
  user_id: string;
  device_id: string;
  agent_key: string;
  name: string;
}

export interface MemberOp {
  op: 'upsert' | 'remove';
  agent_id: string;
  host_device_id?: string;
  duty?: string;
}

export interface TaskOp {
  op: 'insert' | 'update' | 'lease';
  task_id: string;
  goal?: string;
  acceptance?: string;
  status?: TaskStatus;
  assignee_agent_id?: string | null;
  epoch?: number;
  claimed_by_device_id?: string | null;
  lease_expires_at?: number | null;
  expected_revision?: number;
  expected_epoch?: number;
  expected_device_id?: string;
  patch?: Record<string, unknown>;
}

export interface StepOp {
  op: 'insert' | 'update';
  task_id: string;
  step_id: string;
  epoch: number;
  attempt?: number;
  assignee_agent_id?: string;
  depends_on?: string[];
  status?: StepStatus;
  deadline_at?: number | null;
  lease_expires_at?: number | null;
  claimed_by_device_id?: string | null;
  result?: Record<string, unknown>;
  expected_status?: StepStatus;
  patch?: Record<string, unknown>;
}

export interface ArtifactOp {
  op: 'insert_version' | 'set_status';
  task_id?: string | null;
  artifact_id: string;
  version?: number;
  title?: string;
  content_hash?: string;
  uri?: string;
  citations?: unknown[];
  open_issues?: unknown[];
  status?: string;
}

export interface EventSpec {
  event_id: string;
  task_id?: string | null;
  sender_kind: 'user' | 'agent' | 'system';
  sender_id: string;
  sender_device_id?: string | null;
  kind: string;
  reply_to?: string | null;
  command_id?: string | null;
  body?: Record<string, unknown>;
}

export interface CommitRequest {
  user_id: string;
  group_id: string;
  expected_group_revision?: number | null;
  expected_membership_version?: number | null;
  bump_membership?: boolean;
  lead_agent_id?: string | null;
  member_ops?: MemberOp[];
  task_ops?: TaskOp[];
  step_ops?: StepOp[];
  artifact_op?: ArtifactOp | null;
  event?: EventSpec | null;
}

export interface CommitResponse {
  ok: boolean;
  code?: string;
  message?: string;
  deduplicated?: boolean;
  seq?: number | null;
  membership_version?: number;
  group_revision?: number;
  current_revision?: number;
  event?: EventRow | null;
  task?: TaskRow | null;
  tasks?: TaskRow[];
  steps?: StepRow[];
  artifact?: ArtifactRow | null;
}

export interface GroupSnapshot {
  group: GroupRow | null;
  members: MemberRow[];
  tasks: TaskRow[];
  steps: StepRow[];
  artifacts: ArtifactRow[];
}

export type Decision =
  | { ok: true; commit?: CommitRequest; createGroup?: { space_id: string; group_id: string; name: string }; response?: Record<string, unknown> }
  | { ok: false; status: number; code: string; message: string; details?: Record<string, unknown> };

export interface CallerContext {
  userId: string;
  isService?: boolean;
}
