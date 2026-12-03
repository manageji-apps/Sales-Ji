import 'db.dart';
import 'store.dart';
import 'util.dart';

class ReportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;
  ReportTable(this.title, this.headers, this.rows, {this.notes = const []});
}

class DateRange {
  final DateTime from, to; // inclusive
  const DateRange(this.from, this.to);
  bool has(String? s) {
    final d = parseDate(s);
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }

  String get label => '${fmtDate(dateStr(from))} to ${fmtDate(dateStr(to))}';
}

String _n(num v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);
String d(Rec x, String k) => x.s(k).isEmpty ? '' : fmtDate(x.s(k));

/// The reports of the requirements document. Every figure is calculated from the recorded data, not typed in.
const reportNames = ['Customers and prospects', 'Enquiries and quotations', 'Enquiries and quotations by status', 'Overdue enquiries and quotations', 'Sales orders', 'Sales orders by status', 'Sales orders by customer', 'Overdue sales orders', 'Invoices and collections', 'Invoices and collections by status', 'Invoices and collections by customer', 'Overdue invoices and collections', 'Payments', 'Payments by mode', 'Targets and incentives', 'Overdue targets and incentives', 'Field activity'];

Future<ReportTable> buildReport(String name, DateRange r) async {
  switch (name) {
    case 'Customers and prospects':
      final rows = [for (final x in await Store.sorted(tCustomer)) if (true) [x.s('name'), x.s('contact'), x.s('mobile'), x.s('territory'), x.s('category'), x.s('creditDays')]];
      return ReportTable(name, ['Name', 'Contact', 'Mobile', 'Territory', 'Category', 'Credit days'], rows, notes: []);
    case 'Enquiries and quotations':
      final rows = [for (final x in await Store.sorted(tEnquiry)) if (r.has(x.s('quoteDate'))) [x.s('no'), x.s('customerName'), x.s('product'), x.s('qty'), x.s('price'), d(x, 'quoteDate'), d(x, 'validTill')]];
      return ReportTable(name, ['No', 'Customer', 'Product', 'Qty', 'Price', 'Quote date', 'Valid till'], rows, notes: []);
    case 'Enquiries and quotations by status':
      final rs = [for (final x in await Store.list(tEnquiry)) if (r.has(x.s('quoteDate'))) x];
      final by = <String, int>{};
      for (final x in rs) {
        final k = x.s('status').isEmpty ? '(none)' : x.s('status');
        by[k] = (by[k] ?? 0) + 1;
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value}']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Status', 'Count'], rows, notes: [r.label]);
    case 'Overdue enquiries and quotations':
      final rows = [for (final x in await Store.sorted(tEnquiry)) if (r.has(x.s('quoteDate')) && (enquiryAlert(x) == 3)) [x.s('no'), x.s('customerName'), x.s('product'), x.s('qty'), x.s('price'), d(x, 'quoteDate'), d(x, 'validTill')]];
      return ReportTable(name, ['No', 'Customer', 'Product', 'Qty', 'Price', 'Quote date', 'Valid till'], rows, notes: ['Records whose date has passed and which are not finished.']);
    case 'Sales orders':
      final rows = [for (final x in await Store.sorted(tOrder)) if (r.has(x.s('orderDate'))) [x.s('no'), x.s('customerName'), d(x, 'orderDate'), x.s('amount'), x.s('discount'), x.s('total'), d(x, 'deliveryDate')]];
      return ReportTable(name, ['No', 'Customer', 'Order date', 'Amount', 'Discount', 'Total', 'Delivery date'], rows, notes: []);
    case 'Sales orders by status':
      final rs = [for (final x in await Store.list(tOrder)) if (r.has(x.s('orderDate'))) x];
      final by = <String, int>{};
      for (final x in rs) {
        final k = x.s('status').isEmpty ? '(none)' : x.s('status');
        by[k] = (by[k] ?? 0) + 1;
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value}']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Status', 'Count'], rows, notes: [r.label]);
    case 'Sales orders by customer':
      final rs = [for (final x in await Store.list(tOrder)) if (r.has(x.s('orderDate'))) x];
      final by = <String, List<Rec>>{};
      for (final x in rs) {
        by.putIfAbsent(x.s('customerName').isEmpty ? '(none)' : x.s('customerName'), () => []).add(x);
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value.length}', _n(e.value.fold<double>(0, (a, x) => a + (double.tryParse(x.s('total')) ?? 0)))]];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Customer', 'Count', 'Total'], rows, notes: [r.label]);
    case 'Overdue sales orders':
      final rows = [for (final x in await Store.sorted(tOrder)) if (r.has(x.s('orderDate')) && (orderAlert(x) == 3)) [x.s('no'), x.s('customerName'), d(x, 'orderDate'), x.s('amount'), x.s('discount'), x.s('total'), d(x, 'deliveryDate')]];
      return ReportTable(name, ['No', 'Customer', 'Order date', 'Amount', 'Discount', 'Total', 'Delivery date'], rows, notes: ['Records whose date has passed and which are not finished.']);
    case 'Invoices and collections':
      final rows = [for (final x in await Store.sorted(tInvoice)) if (r.has(x.s('invoiceDate'))) [x.s('no'), x.s('customerName'), d(x, 'invoiceDate'), d(x, 'dueDate'), x.s('amount'), x.s('discount'), x.s('taxPct')]];
      return ReportTable(name, ['No', 'Customer', 'Invoice date', 'Due date', 'Amount', 'Discount', 'Tax %'], rows, notes: []);
    case 'Invoices and collections by status':
      final rs = [for (final x in await Store.list(tInvoice)) if (r.has(x.s('invoiceDate'))) x];
      final by = <String, int>{};
      for (final x in rs) {
        final k = x.s('status').isEmpty ? '(none)' : x.s('status');
        by[k] = (by[k] ?? 0) + 1;
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value}']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Status', 'Count'], rows, notes: [r.label]);
    case 'Invoices and collections by customer':
      final rs = [for (final x in await Store.list(tInvoice)) if (r.has(x.s('invoiceDate'))) x];
      final by = <String, List<Rec>>{};
      for (final x in rs) {
        by.putIfAbsent(x.s('customerName').isEmpty ? '(none)' : x.s('customerName'), () => []).add(x);
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value.length}', _n(e.value.fold<double>(0, (a, x) => a + (double.tryParse(x.s('total')) ?? 0)))]];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Customer', 'Count', 'Total'], rows, notes: [r.label]);
    case 'Overdue invoices and collections':
      final rows = [for (final x in await Store.sorted(tInvoice)) if (r.has(x.s('invoiceDate')) && (invoiceAlert(x) == 3)) [x.s('no'), x.s('customerName'), d(x, 'invoiceDate'), d(x, 'dueDate'), x.s('amount'), x.s('discount'), x.s('taxPct')]];
      return ReportTable(name, ['No', 'Customer', 'Invoice date', 'Due date', 'Amount', 'Discount', 'Tax %'], rows, notes: ['Records whose date has passed and which are not finished.']);
    case 'Payments':
      final rows = [for (final x in await Store.sorted(tPayment)) if (r.has(x.s('payDate'))) [x.s('no'), x.s('invoiceName'), d(x, 'payDate'), x.s('amount'), x.s('mode'), x.s('reference'), x.s('note')]];
      return ReportTable(name, ['No', 'Invoice', 'Pay date', 'Amount', 'Mode', 'Reference', 'Note'], rows, notes: []);
    case 'Payments by mode':
      final rs = [for (final x in await Store.list(tPayment)) if (r.has(x.s('payDate'))) x];
      final by = <String, List<Rec>>{};
      for (final x in rs) {
        by.putIfAbsent(x.s('mode').isEmpty ? '(none)' : x.s('mode'), () => []).add(x);
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value.length}', _n(e.value.fold<double>(0, (a, x) => a + (double.tryParse(x.s('amount')) ?? 0)))]];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Mode', 'Count', 'Amount'], rows, notes: [r.label]);
    case 'Targets and incentives':
      final rows = [for (final x in await Store.sorted(tTarget)) if (r.has(x.s('month'))) [x.s('person'), d(x, 'month'), x.s('target'), x.s('achieved'), x.s('incentive')]];
      return ReportTable(name, ['Person', 'Month', 'Target', 'Achieved', 'Incentive'], rows, notes: []);
    case 'Overdue targets and incentives':
      final rows = [for (final x in await Store.sorted(tTarget)) if (r.has(x.s('month')) && (targetAlert(x) == 3)) [x.s('person'), d(x, 'month'), x.s('target'), x.s('achieved'), x.s('incentive')]];
      return ReportTable(name, ['Person', 'Month', 'Target', 'Achieved', 'Incentive'], rows, notes: ['Records whose date has passed and which are not finished.']);
    case 'Field activity':
      final rows = [for (final x in await Store.sorted(tVisit)) if (r.has(x.s('visitDate'))) [x.s('customerName'), d(x, 'visitDate'), x.s('executive'), x.s('expense')]];
      return ReportTable(name, ['Customer', 'Visit date', 'Executive', 'Expense'], rows, notes: []);
  }
  return ReportTable(name, ['Report'], const [], notes: ['Unknown report']);
}
