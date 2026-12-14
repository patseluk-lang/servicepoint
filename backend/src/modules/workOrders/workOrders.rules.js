export const STATUS = {
  NEW: 'NEW',
  ASSIGNED: 'ASSIGNED',
  ACCEPTED: 'ACCEPTED',
  IN_PROGRESS: 'IN_PROGRESS',
  WAITING_FOR_PARTS: 'WAITING_FOR_PARTS',
  COMPLETED: 'COMPLETED',
  CANCELLED: 'CANCELLED',
};

export const CLOSED_STATUSES = [STATUS.COMPLETED, STATUS.CANCELLED];
export const ACTIVE_STATUSES = Object.values(STATUS).filter((s) => !CLOSED_STATUSES.includes(s));

const OFFICE = ['ADMIN', 'DISPATCHER'];

// Status actions: which statuses they start from, where they lead, and who may run them.
// `assignedOnly` means the user must be the technician assigned to the work order.
export const TRANSITIONS = {
  assign: { from: [STATUS.NEW, STATUS.ASSIGNED], to: STATUS.ASSIGNED, roles: OFFICE },
  accept: { from: [STATUS.ASSIGNED], to: STATUS.ACCEPTED, roles: ['TECHNICIAN'], assignedOnly: true },
  start: { from: [STATUS.ACCEPTED], to: STATUS.IN_PROGRESS, roles: ['TECHNICIAN'], assignedOnly: true },
  'wait-parts': {
    from: [STATUS.IN_PROGRESS],
    to: STATUS.WAITING_FOR_PARTS,
    roles: ['TECHNICIAN'],
    assignedOnly: true,
  },
  resume: {
    from: [STATUS.WAITING_FOR_PARTS],
    to: STATUS.IN_PROGRESS,
    roles: ['TECHNICIAN'],
    assignedOnly: true,
  },
  cancel: { from: ACTIVE_STATUSES, to: STATUS.CANCELLED, roles: OFFICE },
};

export const HISTORY_ACTION = {
  assign: 'ASSIGNED',
  accept: 'ACCEPTED',
  start: 'STARTED',
  'wait-parts': 'WAITING_FOR_PARTS',
  resume: 'RESUMED',
  cancel: 'CANCELLED',
};

export const DIAGNOSTICS_STATUSES = [STATUS.IN_PROGRESS, STATUS.WAITING_FOR_PARTS];
export const PARTS_STATUSES = [STATUS.IN_PROGRESS, STATUS.WAITING_FOR_PARTS];

export function formatNumber(number) {
  return `WO-${String(number).padStart(6, '0')}`;
}
