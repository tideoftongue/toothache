export function getShopFootprint(item, anchorR = 1) {
  const count = Number.isInteger(item?.footprint_hexes) && item.footprint_hexes > 0
    ? item.footprint_hexes
    : 1;
  const configured = Array.isArray(item?.footprint) ? item.footprint : [];
  const parity = ((anchorR % 2) + 2) % 2;
  const applicable = configured.filter((offset) =>
    offset.anchor_parity === undefined || offset.anchor_parity === -1 || offset.anchor_parity === parity
  );

  if (applicable.length === count) return applicable;
  if (count === 7) {
    const rowOffsets = parity === 0 ? [-1, 0] : [0, 1];
    return [
      { dq: 0, dr: 0 },
      { dq: -1, dr: 0 },
      { dq: 1, dr: 0 },
      ...[-1, 1].flatMap((dr) => rowOffsets.map((dq) => ({ dq, dr }))),
    ];
  }
  return Array.from({ length: count }, (_, index) => ({ dq: 0, dr: index - Math.floor(count / 2) }));
}