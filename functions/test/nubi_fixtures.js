"use strict";

// Shared test data: a small endocrine lecture and a tiny
// real PDF writer (text pages, Helvetica), so the tests do
// not need any files on disk.

const LECTURE = [
  {n: 1, text: "Endocrine Pancreas\nThe islets of Langerhans contain alpha, beta and delta cells."},
  {n: 2, text: "Insulin\nInsulin is secreted by beta cells of the pancreas when blood glucose rises. Insulin lowers blood glucose by increasing glucose uptake into muscle and fat through GLUT4 transporters."},
  {n: 3, text: "Glucagon\nGlucagon is secreted by alpha cells when blood glucose falls. Glucagon raises blood glucose by stimulating glycogenolysis and gluconeogenesis in the liver."},
  {n: 4, text: "Diabetes Mellitus\nType 1 diabetes is caused by autoimmune destruction of beta cells, so insulin is absent. Type 2 diabetes is caused by insulin resistance with relative insulin deficiency. Fasting plasma glucose of 126 mg/dL or more supports the diagnosis."},
  {n: 5, text: "Thyroid Hormone Synthesis\n" +
    "Step 1: Iodide is actively taken up into the follicular cell by the sodium iodide symporter on the basolateral membrane. " +
    "This trapping step concentrates iodide many times above plasma levels. ".repeat(7) +
    "\n\nStep 2: Iodide is oxidised to iodine by thyroid peroxidase at the apical membrane. " +
    "Step 3: Iodine is attached to tyrosine residues on thyroglobulin, forming MIT and DIT. " +
    "Organification happens in the colloid next to the apical membrane. ".repeat(7) +
    "\n\nStep 4: Coupling of MIT and DIT forms T3, and two DIT form T4. " +
    "Step 5: Thyroglobulin is taken back into the cell and broken down, releasing T3 and T4 into the blood. " +
    "Most of the hormone released is T4, which is converted to T3 in the tissues. ".repeat(3)},
  {n: 6, text: "Adrenal Cortex\nThe zona glomerulosa makes aldosterone. The zona fasciculata makes cortisol. The zona reticularis makes androgens."},
];

function pdfString(s) {
  return s.replace(/\\/g, "\\\\").replace(/\(/g, "\\(").replace(/\)/g, "\\)");
}

// pages: array of arrays of lines.
function makePdf(pages) {
  const objects = [];
  const add = (body) => {
    objects.push(body);
    return objects.length;
  };
  const font = add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>");
  const pagesId = objects.length + 1 + pages.length * 2;
  const kids = [];
  for (const lines of pages) {
    const ops = ["BT", "/F1 12 Tf", "72 720 Td", "14 TL"];
    lines.forEach((line, i) => {
      ops.push(i === 0 ? `(${pdfString(line)}) Tj` : `T* (${pdfString(line)}) Tj`);
    });
    ops.push("ET");
    const stream = ops.join("\n");
    const content = add(`<< /Length ${Buffer.byteLength(stream)} >>\nstream\n${stream}\nendstream`);
    kids.push(add(`<< /Type /Page /Parent ${pagesId} 0 R /MediaBox [0 0 612 792] ` +
      `/Resources << /Font << /F1 ${font} 0 R >> >> /Contents ${content} 0 R >>`));
  }
  add(`<< /Type /Pages /Kids [${kids.map((k) => `${k} 0 R`).join(" ")}] /Count ${kids.length} >>`);
  const catalog = add(`<< /Type /Catalog /Pages ${pagesId} 0 R >>`);

  let out = "%PDF-1.4\n";
  const offsets = [];
  objects.forEach((body, i) => {
    offsets.push(Buffer.byteLength(out));
    out += `${i + 1} 0 obj\n${body}\nendobj\n`;
  });
  const xref = Buffer.byteLength(out);
  out += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const o of offsets) out += `${String(o).padStart(10, "0")} 00000 n \n`;
  out += `trailer\n<< /Size ${objects.length + 1} /Root ${catalog} 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
  return Buffer.from(out, "latin1");
}

module.exports = {LECTURE, makePdf};
