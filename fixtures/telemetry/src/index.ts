import { schema, table, t } from 'spacetimedb/server';

const State = t.enum('State', { idle: t.unit(), detail: t.string() });
const Details = t.object('Details', {
  enabled: t.bool(),
  samples: t.array(t.i16()),
  tag: t.string().optional(),
  state: State,
});

const telemetry = schema({
  sample: table({ public: true }, {
    id: t.u8().primaryKey(),
    unsigned: t.u256(),
    signed: t.i256(),
    payload: t.byteArray(),
    details: Details,
    reading: t.f32(),
    precision: t.f64(),
    owner: t.identity(),
    capturedAt: t.timestamp(),
  }),
});
export default telemetry;

export const recordSample = telemetry.reducer(
  {
    id: t.u8(),
    unsigned: t.u256(),
    signed: t.i256(),
    payload: t.byteArray(),
    details: Details,
    reading: t.f32(),
    precision: t.f64(),
  },
  ({ db, sender, timestamp }, args) => {
    db.sample.insert({ ...args, owner: sender, capturedAt: timestamp });
  },
);
