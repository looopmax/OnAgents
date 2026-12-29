import type { Decision, GroupSnapshot } from './types.ts';
import { TERMINAL_TASK_STATUSES, fail, type DecideContext } from './decide_common.ts';
import { decideMembersUpdate, decideMessage } from './decide_group.ts';
import { decideTaskClaim, decideTaskCreate, decideTaskHeartbeat } from './decide_dispatch.ts';
import { decideStepSubmit } from './decide_result.ts';
import { decideTaskCancel, decideTaskPauseOrResume, decideTaskReview } from './decide_review.ts';

export { TERMINAL_TASK_STATUSES };
export type { DecideContext };

export const USER_ONLY_ACTIONS = new Set([
  'group.members.update',
  'task.create',
  'task.review',
  'task.cancel',
  'task.pause',
  'task.resume',
]);

export function decideAction(action: string, snap: GroupSnapshot, body: Record<string, unknown>, ctx: DecideContext): Decision {
  if (!snap.group) return fail(404, 'GROUP_NOT_FOUND', 'group not found');
  if (USER_ONLY_ACTIONS.has(action) && body.sender_kind === 'agent') {
    return fail(403, 'FORBIDDEN', 'only a user (client) can perform this action');
  }
  switch (action) {
    case 'message.send':
      return decideMessage(snap, body, ctx);
    case 'group.members.update':
      return decideMembersUpdate(snap, body, ctx);
    case 'task.create':
      return decideTaskCreate(snap, body, ctx);
    case 'task.claim':
      return decideTaskClaim(snap, body, ctx);
    case 'task.heartbeat':
      return decideTaskHeartbeat(snap, body, ctx);
    case 'step.submit':
      return decideStepSubmit(snap, body, ctx);
    case 'task.review':
      return decideTaskReview(snap, body, ctx);
    case 'task.cancel':
      return decideTaskCancel(snap, body, ctx);
    case 'task.pause':
      return decideTaskPauseOrResume(snap, body, ctx, false);
    case 'task.resume':
      return decideTaskPauseOrResume(snap, body, ctx, true);
    default:
      return fail(400, 'UNKNOWN_ACTION', `unknown action ${action}`);
  }
}
