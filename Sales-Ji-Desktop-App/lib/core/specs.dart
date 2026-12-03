import 'package:flutter/material.dart';

import 'app_state.dart';
import 'db.dart';
import 'perms.dart';
import 'store.dart';
import 'util.dart';
import '../widgets.dart';

// ====================================================================== record types
const tUnit = 'unit'; // branch / department: the scope a person is assigned to
const tCustomer = 'customer';
const tEnquiry = 'enquiry';
const tOrder = 'order';
const tInvoice = 'invoice';
const tPayment = 'payment';
const tTarget = 'target';
const tVisit = 'visit';
const tAudit = 'audit';
const tSettings = 'settings';
const entityTypes = {tUnit, tCustomer, tEnquiry, tOrder, tInvoice, tPayment, tTarget, tVisit, tAudit, tSettings};
/// Types where the newest write simply wins (no conflict dialog).
const lastWriterWinsTypes = {tAudit, tSettings};
/// Types that must reach a new device before the records that refer to them.
const syncFirstTypes = {tUnit, tCustomer, tTarget};

// ====================================================================== field model
enum FT { text, multiline, number, money, date, time, choice, ref, multiref, flag, phone, email }

class Fld {
  final String key, label;
  final FT t;
  final List<String> opts;
  final String? ref; // record type this field points to
  final bool req;
  final String? hint;
  final String? def;
  const Fld(this.key, this.label, this.t, {this.opts = const [], this.ref, this.req = false, this.hint, this.def});
}

/// A one-tap workflow button on a record (Approve, Resolve, Check out ...): sets fields and saves.
class RecAction {
  final String label;
  final IconData icon;
  final Set<String>? roles; // null = anyone who may edit the record
  final bool Function(Rec) visible;
  final Map<String, dynamic> Function(Rec) apply;
  final String? confirm;
  const RecAction(this.label, this.icon, this.visible, this.apply, {this.roles, this.confirm});
}

/// Records of another type that point to this one (replies of a ticket, movements of an item ...), shown on the detail screen.
class ChildDef {
  final String type, refKey, label;
  const ChildDef(this.type, this.refKey, this.label);
}

typedef SpecBefore = Future<Map<String, dynamic>?> Function(Map<String, dynamic> data, Rec? existing);
typedef SpecAfter = Future<void> Function(Rec rec);

/// 0 = none, 1 = fine (green), 2 = soon (orange), 3 = overdue / expired (light red).
Color? alertTint(int level) => switch (level) { 3 => const Color(0xFFFFDADA), 2 => const Color(0xFFFFE8CC), 1 => const Color(0xFFDDF3E1), _ => null };
Color alertColor(int level) => switch (level) { 3 => const Color(0xFFE5484D), 2 => const Color(0xFFF08A24), _ => const Color(0xFF2EA66B) };

class Spec {
  final String type, title, plural;
  final IconData icon;
  final Color color;
  final List<Fld> fields;
  final String Function(Rec) titleOf;
  final String Function(Rec) subtitleOf;
  final String? statusKey; // field shown as a coloured chip
  final String? numberPrefix; // e.g. 'TKT' -> TKT-2026-001 in field `no`
  final String? dateKey; // used to sort
  final bool descending;
  final int Function(Rec)? alert; // colour coding of a row (see alertTint)
  final List<RecAction> actions;
  final List<ChildDef> children;
  final SpecBefore? beforeSave;
  final SpecAfter? afterSave;
  final int? alertRecent; // the Alerts screen only lists records of the last N days (history types)
  final String? privType; // (not used by the generated apps)
  final List<Fld> privFields;
  const Spec({
    required this.type, required this.title, required this.plural, required this.icon, required this.color, required this.fields,
    required this.titleOf, required this.subtitleOf, this.statusKey, this.numberPrefix, this.dateKey, this.descending = false,
    this.alert, this.actions = const [], this.children = const [], this.beforeSave, this.afterSave, this.alertRecent, this.privType, this.privFields = const [],
  });

  Fld? field(String k) {
    for (final f in [...fields, ...privFields]) {
      if (f.key == k) return f;
    }
    return null;
  }
}

String _s(Rec r, String k) => r.s(k);

/// 1234567.5 -> "12,34,567.50" (Indian digit grouping).
String money(num v) {
  final neg = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  var i = parts[0];
  if (i.length > 3) {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final g = <String>[];
    while (rest.length > 2) {
      g.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) g.insert(0, rest);
    i = '${g.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$i.${parts[1]}';
}

/// Colour of a status chip.
Color statusColor(String s) {
  const green = {'Active', 'Approved', 'Completed', 'Resolved', 'Closed', 'Done', 'Present', 'Received', 'Valid', 'Delivered', 'Paid', 'Available', 'Verified', 'Passed', 'Fixed'};
  const orange = {'Pending', 'Planned', 'Requested', 'Submitted', 'New', 'Open', 'In progress', 'In Progress', 'On hold', 'On Hold', 'Assigned', 'Waiting', 'Late', 'Half day', 'Draft', 'Scheduled', 'Due soon', 'Low stock'};
  const red = {'Rejected', 'Cancelled', 'Inactive', 'Absent', 'Overdue', 'Expired', 'Breached', 'Urgent', 'Failed', 'Out of stock', 'Suspended'};
  if (green.contains(s)) return const Color(0xFF2E9E5B);
  if (orange.contains(s)) return const Color(0xFFE08A00);
  if (red.contains(s)) return const Color(0xFFD64545);
  return const Color(0xFF3F7FEA);
}

double num_(Rec r, String k) => double.tryParse(r.s(k)) ?? 0;
String _joinNonEmpty(Iterable<String> a, [String sep = ' · ']) => a.where((x) => x.trim().isNotEmpty).join(sep);
int daysTo(String? date) {
  final d = parseDate(date);
  return d == null ? 99999 : d.difference(today()).inDays;
}
/// Light red when the date has passed, orange when it is within [soon] days, green otherwise (0 when there is no date).
int dateAlert(String? date, [int soon = 10]) {
  if (date == null || date.isEmpty) return 0;
  final n = daysTo(date);
  return n < 0 ? 3 : (n <= soon ? 2 : 1);
}

// ====================================================================== choices
const customerCategory = ['Prospect', 'Customer', 'Key account'];
const enquiryStatus = ['New', 'Quoted', 'Won', 'Lost'];
const orderStatus = ['Draft', 'Approved', 'Dispatched', 'Delivered', 'Cancelled'];
const invoiceStatus = ['Unpaid', 'Part paid', 'Paid'];
const paymentMode = ['Cash', 'UPI', 'Card', 'Bank transfer', 'Cheque', 'Other'];

final specUnit = Spec(
  type: tUnit, title: 'Branch', plural: 'Branches', icon: Icons.apartment_rounded, color: const Color(0xFF8B6CF0),
  fields: const [
    Fld('name', 'Name', FT.text, req: true),
    Fld('code', 'Code', FT.text),
    Fld('address', 'Address / location', FT.multiline),
    Fld('head', 'Head / in-charge', FT.text),
  ],
  titleOf: (r) => _s(r, 'name'), subtitleOf: (r) => _joinNonEmpty([_s(r, 'code'), _s(r, 'head')]),
);

final specCustomer = Spec(
  type: tCustomer, title: 'Customer', plural: 'Customers and prospects', icon: Icons.people_alt_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('name', 'Name', FT.text, req: true),
    Fld('contact', 'Contact', FT.text),
    Fld('mobile', 'Mobile', FT.phone),
    Fld('territory', 'Territory', FT.text),
    Fld('category', 'Category', FT.choice, opts: customerCategory, def: 'Prospect'),
    Fld('creditDays', 'Credit days', FT.number),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('name')]),
  subtitleOf: (r) => _joinNonEmpty([r.s('mobile'), r.s('territory'), r.s('category')]),
  beforeSave: customerBefore,
);

final specEnquiry = Spec(
  type: tEnquiry, title: 'Enquiry / quotation', plural: 'Enquiries and quotations', icon: Icons.receipt_long_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('customerId', 'Customer', FT.ref, ref: tCustomer, req: true),
    Fld('product', 'Product', FT.text, req: true),
    Fld('qty', 'Qty', FT.number),
    Fld('price', 'Price', FT.money),
    Fld('quoteDate', 'Quote date', FT.date, req: true),
    Fld('validTill', 'Valid till', FT.date),
    Fld('followUp', 'Follow up', FT.date),
    Fld('status', 'Status', FT.choice, opts: enquiryStatus, def: 'New'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('customerName'), r.s('product')]),
  subtitleOf: (r) => _joinNonEmpty([(r.s('price').isEmpty ? '' : money(num_(r, 'price'))), fmtDate(r.s('validTill')), r.s('status')]),
  statusKey: 'status',
  numberPrefix: 'QTN',
  dateKey: 'quoteDate',
  descending: true,
  alert: (r) => enquiryAlert(r),
  actions: [
      RecAction('Won', Icons.emoji_events_rounded, (r) => r.s('status') == 'New' || r.s('status') == 'Quoted', (r) => {'status': 'Won'}, ),
      RecAction('Lost', Icons.thumb_down_alt_rounded, (r) => r.s('status') == 'New' || r.s('status') == 'Quoted', (r) => {'status': 'Lost'}, ),
    ],
);

final specOrder = Spec(
  type: tOrder, title: 'Sales order', plural: 'Sales orders', icon: Icons.inventory_2_rounded, color: const Color(0xFFF08A24),
  fields: [
    Fld('customerId', 'Customer', FT.ref, ref: tCustomer, req: true),
    Fld('orderDate', 'Order date', FT.date, req: true),
    Fld('items', 'Items', FT.multiline),
    Fld('amount', 'Amount', FT.money),
    Fld('discount', 'Discount', FT.money),
    Fld('total', 'Total', FT.money),
    Fld('deliveryDate', 'Delivery date', FT.date),
    Fld('mobile', 'Mobile', FT.phone),
    Fld('status', 'Status', FT.choice, opts: orderStatus, def: 'Draft'),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('customerName')]),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('orderDate')), (r.s('total').isEmpty ? '' : money(num_(r, 'total'))), r.s('status')]),
  statusKey: 'status',
  numberPrefix: 'SO',
  dateKey: 'orderDate',
  descending: true,
  alert: (r) => orderAlert(r),
  beforeSave: orderBefore,
  actions: [
      RecAction('Approve', Icons.thumb_up_alt_rounded, (r) => r.s('status') == 'Draft', (r) => {'status': 'Approved'}, roles: {'org_admin', 'head'}, ),
      RecAction('Dispatch', Icons.local_shipping_rounded, (r) => r.s('status') == 'Approved', (r) => {'status': 'Dispatched'}, roles: {'org_admin', 'head', 'backoffice'}, ),
      RecAction('Delivered', Icons.task_alt, (r) => r.s('status') == 'Dispatched', (r) => {'status': 'Delivered'}, roles: {'org_admin', 'head', 'backoffice'}, ),
    ],
);

final specInvoice = Spec(
  type: tInvoice, title: 'Invoice', plural: 'Invoices and collections', icon: Icons.event_note_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('customerId', 'Customer', FT.ref, ref: tCustomer, req: true),
    Fld('invoiceDate', 'Invoice date', FT.date, req: true),
    Fld('dueDate', 'Due date', FT.date),
    Fld('items', 'Items', FT.multiline),
    Fld('amount', 'Amount', FT.money),
    Fld('discount', 'Discount', FT.money),
    Fld('taxPct', 'Tax %', FT.number, def: '0'),
    Fld('total', 'Total', FT.money),
    Fld('paid', 'Paid', FT.money),
    Fld('balance', 'Balance', FT.money),
    Fld('status', 'Status', FT.choice, opts: invoiceStatus, def: 'Unpaid'),
    Fld('mobile', 'Mobile', FT.phone),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('customerName')]),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('invoiceDate')), fmtDate(r.s('dueDate')), (r.s('amount').isEmpty ? '' : money(num_(r, 'amount')))]),
  statusKey: 'status',
  numberPrefix: 'INV',
  dateKey: 'invoiceDate',
  descending: true,
  alert: (r) => invoiceAlert(r),
  beforeSave: invoiceBefore,
  children: [ChildDef(tPayment, 'invoiceId', 'Payments')],
);

final specPayment = Spec(
  type: tPayment, title: 'Payment', plural: 'Payments', icon: Icons.assignment_rounded, color: const Color(0xFFE5484D),
  fields: [
    Fld('invoiceId', 'Invoice', FT.ref, ref: tInvoice, req: true),
    Fld('payDate', 'Pay date', FT.date, req: true),
    Fld('amount', 'Amount', FT.money, req: true),
    Fld('mode', 'Mode', FT.choice, opts: paymentMode, def: 'Cash'),
    Fld('reference', 'Reference', FT.text),
    Fld('note', 'Note', FT.text),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('invoiceName')]),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('payDate')), (r.s('amount').isEmpty ? '' : money(num_(r, 'amount'))), r.s('mode')]),
  numberPrefix: 'RCP',
  dateKey: 'payDate',
  descending: true,
  beforeSave: paymentBefore,
  afterSave: paymentAfter,
);

final specTarget = Spec(
  type: tTarget, title: 'Target', plural: 'Targets and incentives', icon: Icons.payments_rounded, color: const Color(0xFF0EA5C6),
  fields: [
    Fld('person', 'Person', FT.text, req: true),
    Fld('month', 'Month', FT.date, req: true),
    Fld('target', 'Target', FT.money),
    Fld('achieved', 'Achieved', FT.money),
    Fld('incentive', 'Incentive', FT.money),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('person')]),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('month')), (r.s('target').isEmpty ? '' : money(num_(r, 'target'))), (r.s('achieved').isEmpty ? '' : money(num_(r, 'achieved')))]),
  dateKey: 'month',
  descending: true,
  alert: (r) => targetAlert(r),
);

final specVisit = Spec(
  type: tVisit, title: 'Field visit', plural: 'Field activity', icon: Icons.build_rounded, color: const Color(0xFFF0668F),
  fields: [
    Fld('customerId', 'Customer', FT.ref, ref: tCustomer),
    Fld('visitDate', 'Visit date', FT.date, req: true),
    Fld('executive', 'Executive', FT.text),
    Fld('notes', 'Notes', FT.multiline),
    Fld('expense', 'Expense', FT.money),
    Fld('unitId', 'Branch', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('customerName'), fmtDate(r.s('visitDate'))]),
  subtitleOf: (r) => _joinNonEmpty([r.s('executive'), (r.s('expense').isEmpty ? '' : money(num_(r, 'expense')))]),
  dateKey: 'visitDate',
  descending: true,
  beforeSave: visitBefore,
);

final Map<String, Spec> specs = {
  tUnit: specUnit,
  tCustomer: specCustomer,
  tEnquiry: specEnquiry,
  tOrder: specOrder,
  tInvoice: specInvoice,
  tPayment: specPayment,
  tTarget: specTarget,
  tVisit: specVisit,
};

/// Choices a person may pick (approvals can only be given by the right roles; the spreadsheet script refuses them from anyone else).
List<String> domainOptions(Spec spec, Fld f, Map<String, dynamic> v) {
  if (spec.type == tOrder && f.key == 'status' && !Perms.hasAny({'org_admin', 'head'})) return [for (final o in f.opts) if (o != 'Approved') o];
  return f.opts;
}

/// Called when a field changes in a form (dependent choices).
void domainOnChange(Spec spec, String key, Map<String, dynamic> v) {
}

void _say(String m) {
  final c = navKey.currentContext;
  if (c != null) toast(c, m);
}

double _r2(double v) => double.parse(v.toStringAsFixed(2));

double _nv(dynamic v) => double.tryParse('${v ?? ''}') ?? 0;


Future<Map<String, dynamic>?> customerBefore(Map<String, dynamic> data, Rec? existing) async {
  final d = data;
  if (existing == null && '${d['name'] ?? ''}'.isNotEmpty) {
    if ((await Store.list(tCustomer)).any((x) => x.s('name').toLowerCase() == '${d['name'] ?? ''}'.toLowerCase())) {
      _say('This name already exists.');
      return null;
    }
  }
  return d;
}

int enquiryAlert(Rec r) => (r.s('status') == 'Won' || r.s('status') == 'Lost') ? 1 : (r.s('validTill').isNotEmpty && daysTo(r.s('validTill')) < 0 ? 3 : dateAlert(r.s('followUp'), 2));

int orderAlert(Rec r) {
  if ({'Delivered', 'Cancelled'}.contains(r.s('status'))) return 1;
  return dateAlert(r.s('deliveryDate'), 3);
}

Map<String, dynamic> _calcOrder(Map<String, dynamic> d) {
  d['total'] = double.parse((_nv(d['amount'])-_nv(d['discount'])).toStringAsFixed(2));
  return d;
}

Future<Map<String, dynamic>?> orderBefore(Map<String, dynamic> data, Rec? existing) async {
  final d = data;
  _calcOrder(d);
  return d;
}

int invoiceAlert(Rec r) {
  if ({'Paid'}.contains(r.s('status'))) return 1;
  if (num_(r, 'balance') <= 0.5) return 1;
  return dateAlert(r.s('dueDate'), 5);
}

Map<String, dynamic> _calcInvoice(Map<String, dynamic> d) {
  d['total'] = double.parse(((_nv(d['amount'])-_nv(d['discount']))*(1+_nv(d['taxPct'])/100)).toStringAsFixed(2));
  d['balance'] = double.parse((_nv(d['total'])-_nv(d['paid'])).toStringAsFixed(2));
  return d;
}

Future<Map<String, dynamic>?> invoiceBefore(Map<String, dynamic> data, Rec? existing) async {
  final d = data;
  if (_nv(d['discount']) > _nv(d['amount'])) {
    _say('Discount cannot be more than the amount.');
    return null;
  }
  _calcInvoice(d);
  d['status'] = _nv(d['balance']) <= 0.5 ? 'Paid' : (_nv(d['paid']) > 0 ? 'Part paid' : 'Unpaid');
  return d;
}

Future<Map<String, dynamic>?> paymentBefore(Map<String, dynamic> data, Rec? existing) async {
  final d = data;
  if (_nv(d['amount']) <= 0) {
    _say('Amount must be more than zero.');
    return null;
  }
  return d;
}

Future<void> paymentAfter(Rec rec) async {
  final pid = rec.s('invoiceId');
  if (pid.isNotEmpty) {
    final p = await Store.get(pid);
    if (p != null) {
      var sum = 0.0;
      for (final c in await Store.list(tPayment)) {
        if (c.s('invoiceId') != pid) continue;
        sum += _nv(c.data['amount']) * 1;
      }
      final nd = <String, dynamic>{...p.data, 'paid': double.parse(sum.toStringAsFixed(2))};
      final nd2 = await invoiceBefore(nd, p);
      if (nd2 == null) return;
      await Store.save(tInvoice, id: p.id, data: nd2, audit: false);
    }
  }
}

int targetAlert(Rec r) => num_(r, 'target') <= 0 ? 0 : (num_(r, 'achieved') >= num_(r, 'target') ? 1 : (daysTo(r.s('month')) < -31 ? 3 : 2));

Future<Map<String, dynamic>?> visitBefore(Map<String, dynamic> data, Rec? existing) async {
  final d = data;
  if ('${d['executive'] ?? ''}'.isEmpty) d['executive'] = AppState.instance.userName;
  return d;
}