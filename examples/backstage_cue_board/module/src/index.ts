import { SenderError, schema, table, t } from 'spacetimedb/server';

const Phase = t.enum('Phase', { standby: t.unit(), go: t.unit(), complete: t.unit() });
const board = schema({
  cue: table({ public: true }, {
    id: t.u32().primaryKey(),
    department: t.string(),
    label: t.string(),
    phase: Phase,
  }),
});
export default board;

export const init = board.init(({ db }) => {
  db.cue.insert({ id: 11, department: 'lighting', label: 'House lights down', phase: { tag: 'standby' } });
  db.cue.insert({ id: 12, department: 'lighting', label: 'Spotlight on', phase: { tag: 'standby' } });
  db.cue.insert({ id: 21, department: 'sound', label: 'Walk-in music', phase: { tag: 'standby' } });
  db.cue.insert({ id: 22, department: 'sound', label: 'Opening bell', phase: { tag: 'standby' } });
});

export const advanceCue = board.reducer({ id: t.u32(), phase: Phase }, ({ db }, { id, phase }) => {
  const cue = db.cue.id.find(id);
  if (!cue) throw new SenderError('Unknown cue');
  const advances = (cue.phase.tag === 'standby' && phase.tag === 'go')
    || (cue.phase.tag === 'go' && phase.tag === 'complete');
  if (!advances) throw new SenderError('Cues advance from standby to go to complete');
  db.cue.id.update({ ...cue, phase });
});
