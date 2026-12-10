import { SenderError, schema, table, t } from 'spacetimedb/server';

const ProbeState = t.enum('ProbeState', { measuring: t.unit(), fault: t.unit() });
const BatchStatus = t.enum('BatchStatus', { normal: t.unit(), excursion: t.unit(), fault: t.unit() });
const Batch = t.object('Batch', {
  temperatures: t.array(t.i16()),
  state: ProbeState,
  note: t.string().optional(),
});

// Example bounds in whole degrees Celsius.
const demoMin = 2;
const demoMax = 8;

const coldChain = schema({
  reading: table({ public: true }, {
    id: t.u32().primaryKey(),
    shipment: t.string(),
    capturedAt: t.timestamp(),
    batch: Batch,
    status: BatchStatus,
  }),
});
export default coldChain;

export const recordBatch = coldChain.reducer(
  { id: t.u32(), shipment: t.string(), batch: Batch },
  ({ db, timestamp }, { id, shipment, batch }) => {
    const empty = batch.temperatures.length === 0;
    if (batch.state.tag === 'fault' ? !empty : empty) {
      throw new SenderError('A measuring probe must supply readings; a fault supplies none');
    }
    const outsideRange = batch.temperatures.some(c => c < demoMin || c > demoMax);
    const status = batch.state.tag === 'fault' ? 'fault' : outsideRange ? 'excursion' : 'normal';
    db.reading.insert({ id, shipment, capturedAt: timestamp, batch, status: { tag: status } });
  },
);
