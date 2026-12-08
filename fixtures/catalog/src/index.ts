import { SenderError, schema, table, t } from 'spacetimedb/server';

const catalog = schema({
  item: table({ public: true }, {
    id: t.u32().primaryKey(),
    label: t.string(),
    quantity: t.u32(),
  }),
});
export default catalog;

export const init = catalog.init(({ db }) => {
  db.item.insert({ id: 1, label: 'Paper', quantity: 10 });
  db.item.insert({ id: 2, label: 'Ink', quantity: 20 });
});

export const assignQuantity = catalog.reducer(
  { id: t.u32(), quantity: t.u32() },
  ({ db }, { id, quantity }) => {
    const item = db.item.id.find(id);
    if (!item) throw new SenderError('Unknown item');
    db.item.id.update({ ...item, quantity });
  },
);

export const transfer = catalog.reducer(
  { from: t.u32(), to: t.u32(), quantity: t.u32() },
  ({ db }, { from, to, quantity }) => {
    const source = db.item.id.find(from);
    const destination = db.item.id.find(to);
    if (!source || !destination || from === to || source.quantity < quantity) {
      throw new SenderError('Invalid transfer');
    }
    db.item.id.update({ ...source, quantity: source.quantity - quantity });
    db.item.id.update({ ...destination, quantity: destination.quantity + quantity });
  },
);

export const addItem = catalog.reducer(
  { id: t.u32(), label: t.string(), quantity: t.u32() },
  ({ db }, row) => { db.item.insert(row); },
);

export const removeItem = catalog.reducer(
  { id: t.u32() },
  ({ db }, { id }) => { db.item.id.delete(id); },
);

export const increaseQuantity = catalog.reducer(
  { id: t.u32() },
  ({ db }, { id }) => {
    const row = db.item.id.find(id);
    if (!row) throw new SenderError('Unknown item');
    db.item.id.update({ ...row, quantity: row.quantity + 1 });
  },
);
