import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class PdfBrandingHeader {
  final String institutionName;
  final String crmTitle;
  final String? address;
  final String? phone;
  final String? affiliationBoard;
  final String? receiptFooter;
  final bool showVendorBranding;
  final String poweredByText;

  const PdfBrandingHeader({
    required this.institutionName,
    required this.crmTitle,
    this.address,
    this.phone,
    this.affiliationBoard,
    this.receiptFooter,
    required this.showVendorBranding,
    required this.poweredByText,
  });
}

class PdfGenerators {
  PdfGenerators._();

  /// Replaces non-WinAnsi glyphs (like bullets/em-dashes/rupee symbol) so
  /// standard PDF Helvetica never renders missing-glyph boxes.
  static String _safeText(String input) {
    return input
        .replaceAll('\u2022', '|')
        .replaceAll('\u2014', '-')
        .replaceAll('\u2013', '-')
        .replaceAll('\u20B9', 'INR ')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll(RegExp(r'[^\x09\x0A\x0D\x20-\xFF]'), '?');
  }

  static String buildReceiptFileName(Map<String, dynamic> receipt) {
    final student = '${receipt['student_name'] ?? 'Student'}'.trim();
    final title = '${receipt['invoice_title'] ?? receipt['title'] ?? receipt['receipt_no'] ?? 'Fee_Receipt'}'.trim();
    final raw = '${student}_-_$title';
    final sanitized = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return '${sanitized.isEmpty ? 'Fee_Receipt' : sanitized}.pdf';
  }

  static String amountInWords(num amount) {
    final whole = amount.floor();
    if (whole <= 0) return 'Zero Rupees Only';
    const ones = [
      '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
      'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
      'Seventeen', 'Eighteen', 'Nineteen',
    ];
    const tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

    String twoDigits(int n) {
      if (n < 20) return ones[n];
      final t = tens[n ~/ 10];
      final o = ones[n % 10];
      return o.isEmpty ? t : '$t $o';
    }

    String threeDigits(int n) {
      if (n < 100) return twoDigits(n);
      final h = '${ones[n ~/ 100]} Hundred';
      final rem = n % 100;
      return rem == 0 ? h : '$h ${twoDigits(rem)}';
    }

    final parts = <String>[];
    var rem = whole;
    if (rem >= 10000000) {
      parts.add('${threeDigits(rem ~/ 10000000)} Crore');
      rem %= 10000000;
    }
    if (rem >= 100000) {
      parts.add('${twoDigits(rem ~/ 100000)} Lakh');
      rem %= 100000;
    }
    if (rem >= 1000) {
      parts.add('${twoDigits(rem ~/ 1000)} Thousand');
      rem %= 1000;
    }
    if (rem > 0) {
      parts.add(threeDigits(rem));
    }
    return '${parts.join(' ')} Rupees Only';
  }

  static pw.Widget _header(PdfBrandingHeader brand, String documentTitle) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: PdfColors.green50,
            border: pw.Border.all(color: PdfColors.green200),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      _safeText(brand.institutionName),
                      style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: PdfColors.green900),
                    ),
                    if (brand.affiliationBoard != null && brand.affiliationBoard!.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text(_safeText(brand.affiliationBoard!), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                    if (brand.address != null && brand.address!.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text(_safeText(brand.address!), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                    if (brand.phone != null && brand.phone!.isNotEmpty) ...[
                      pw.SizedBox(height: 2),
                      pw.Text('Tel: ${_safeText(brand.phone!)}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    ],
                  ],
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: pw.BoxDecoration(
                  color: PdfColors.green900,
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Text(
                  _safeText(documentTitle),
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
      ],
    );
  }

  static pw.Widget _footer(PdfBrandingHeader brand) {
    final customFooter = brand.receiptFooter?.trim();
    final safeFooter = (customFooter != null &&
            customFooter.isNotEmpty &&
            !customFooter.toLowerCase().contains('elvyntra'))
        ? _safeText(customFooter)
        : '${_safeText(brand.institutionName)} - Computer Generated Document';

    return pw.Column(
      children: [
        pw.Divider(color: PdfColors.grey300),
        pw.SizedBox(height: 4),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(safeFooter, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
            pw.Text('Verified Official Copy', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          ],
        ),
      ],
    );
  }

  static pw.Widget _kvRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 78,
            child: pw.Text(label, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.grey800)),
          ),
          pw.Expanded(child: pw.Text(_safeText(value), style: const pw.TextStyle(fontSize: 8.5))),
        ],
      ),
    );
  }

  static String _money(num? value) => 'INR ${(value ?? 0).toStringAsFixed(2)}';

  static pw.TableRow _summaryRow(String label, String amount, {bool bold = false, PdfColor? bgColor}) {
    final style = pw.TextStyle(
      fontSize: 8.5,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.TableRow(
      decoration: bgColor != null ? pw.BoxDecoration(color: bgColor) : null,
      children: [
        pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5), child: pw.Text(_safeText(label), style: style)),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: pw.Align(alignment: pw.Alignment.centerRight, child: pw.Text(_safeText(amount), style: style)),
        ),
      ],
    );
  }

  static Future<Uint8List> buildFeeReceiptBytes({
    required PdfBrandingHeader brand,
    required Map<String, dynamic> receipt,
  }) async {
    final total = (receipt['total_amount'] as num?) ?? 0;
    final discount = (receipt['discount_amount'] as num?) ?? 0;
    final fine = (receipt['fine_amount'] as num?) ?? 0;
    final thisAmount = (receipt['amount'] as num?) ?? 0;
    final paidToDate = (receipt['paid_amount'] as num?) ?? thisAmount;
    final previouslyPaid = (paidToDate - thisAmount) > 0 ? (paidToDate - thisAmount) : 0;
    final netPayable = (total - discount + fine) < 0 ? 0 : (total - discount + fine);
    final balance = (netPayable - paidToDate) < 0 ? 0 : (netPayable - paidToDate);

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(18),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColors.green50,
                border: pw.Border.all(color: PdfColors.green200),
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          _safeText(brand.institutionName),
                          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.green900),
                        ),
                        if (brand.affiliationBoard != null && brand.affiliationBoard!.isNotEmpty)
                          pw.Text(_safeText(brand.affiliationBoard!), style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                        if (brand.address != null && brand.address!.isNotEmpty)
                          pw.Text(_safeText(brand.address!), style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                        if (brand.phone != null && brand.phone!.isNotEmpty)
                          pw.Text('Tel: ${_safeText(brand.phone!)}', style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.green900,
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Text(
                      'FEE RECEIPT',
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(8),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.grey300),
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('STUDENT DETAILS',
                            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
                        pw.Divider(color: PdfColors.grey300, height: 6),
                        _kvRow('Name:', '${receipt['student_name'] ?? '-'}'),
                        _kvRow('Admission No:', '${receipt['admission_no'] ?? '-'}'),
                        if (receipt['roll_no'] != null && receipt['roll_no'].toString().isNotEmpty)
                          _kvRow('Roll No:', '${receipt['roll_no']}'),
                        _kvRow('Course / Batch:', '${receipt['program_name'] ?? '-'} | ${receipt['cohort_name'] ?? '-'}'),
                      ],
                    ),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(8),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.grey300),
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('RECEIPT DETAILS',
                            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
                        pw.Divider(color: PdfColors.grey300, height: 6),
                        _kvRow('Receipt No:', '${receipt['receipt_no'] ?? '-'}'),
                        _kvRow('Payment Date:', '${receipt['paid_at'] ?? '-'}'.split('T').first),
                        _kvRow('Invoice No:', '${receipt['invoice_no'] ?? '-'}'),
                        _kvRow('Fee Title:', '${receipt['invoice_title'] ?? '-'}'),
                        _kvRow('Payment Mode:', '${receipt['payment_mode'] ?? '-'}'.replaceAll('_', ' ').toUpperCase()),
                        if (receipt['transaction_ref'] != null && receipt['transaction_ref'].toString().isNotEmpty)
                          _kvRow('Reference:', '${receipt['transaction_ref']}'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300),
              columnWidths: {
                0: const pw.FlexColumnWidth(3),
                1: const pw.FlexColumnWidth(1.4),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.green900),
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: pw.Text('Fee Description',
                          style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      child: pw.Align(
                        alignment: pw.Alignment.centerRight,
                        child: pw.Text('Amount',
                            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                      ),
                    ),
                  ],
                ),
                _summaryRow('${receipt['invoice_title'] ?? 'Fee Charges'} (Gross)', _money(total)),
                if (discount > 0) _summaryRow('Less: Discount / Scholarship', '- ${_money(discount)}'),
                if (fine > 0) _summaryRow('Add: Late Fine', '+ ${_money(fine)}'),
                _summaryRow('Net Invoice Payable', _money(netPayable), bold: true, bgColor: PdfColors.grey100),
                if (previouslyPaid > 0) _summaryRow('Less: Previously Paid', '- ${_money(previouslyPaid)}'),
                _summaryRow('Paid in This Receipt', _money(thisAmount), bold: true, bgColor: PdfColors.green50),
                _summaryRow('Remaining Balance Due', _money(balance), bold: true),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(9),
              decoration: pw.BoxDecoration(
                color: PdfColors.green50,
                border: pw.Border.all(color: PdfColors.green300),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Amount Received', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                      pw.Text(_money(thisAmount),
                          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
                    ],
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'In Words: ${amountInWords(thisAmount)}',
                    style: pw.TextStyle(fontSize: 8, fontStyle: pw.FontStyle.italic, color: PdfColors.grey800),
                  ),
                ],
              ),
            ),
            if (receipt['remarks'] != null && receipt['remarks'].toString().isNotEmpty) ...[
              pw.SizedBox(height: 6),
              pw.Text('Remarks: ${_safeText('${receipt['remarks']}')}', style: const pw.TextStyle(fontSize: 8)),
            ],
            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Collected By: ${_safeText('${receipt['collected_by_name'] ?? 'Accounts Desk'}')}',
                        style: const pw.TextStyle(fontSize: 8)),
                    pw.SizedBox(height: 2),
                    pw.Text('Status: ${balance <= 0 ? 'PAID IN FULL' : 'PARTIAL PAYMENT'}',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Container(width: 110, height: 1, color: PdfColors.grey500),
                    pw.SizedBox(height: 3),
                    pw.Text('Authorized Signatory', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            _footer(brand),
          ],
        ),
      ),
    );
    return doc.save();
  }

  static Future<void> printFeeReceipt({
    required PdfBrandingHeader brand,
    required Map<String, dynamic> receipt,
    bool usePrintDialog = false,
  }) async {
    final fileName = buildReceiptFileName(receipt);
    final bytes = await buildFeeReceiptBytes(brand: brand, receipt: receipt);
    if (usePrintDialog) {
      await Printing.layoutPdf(name: fileName, onLayout: (_) async => bytes);
    } else {
      await Printing.sharePdf(bytes: bytes, filename: fileName);
    }
  }

  static Future<void> printPayslip({
    required PdfBrandingHeader brand,
    required int month,
    required int year,
    required Map<String, dynamic> item,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header(brand, 'SALARY PAYSLIP ($month/$year)'),
            _kvRow('Employee:', '${item['employee_name'] ?? '-'} (${item['employee_code'] ?? '-'})'),
            _kvRow('Department / Role:', '${item['department'] ?? '-'} | ${item['designation'] ?? '-'}'),
            _kvRow('Attendance:', 'Working: ${item['working_days']} | Present: ${item['present_days']} | LOP: ${item['lop_days']}'),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headers: ['Component', 'Amount (INR)'],
              data: [
                ['Basic Salary', '${item['basic_salary']}'],
                ['HRA', '${item['hra']}'],
                ['Allowances', '${item['allowances']}'],
                ['Gross Pay', '${item['gross_pay']}'],
                ['Statutory Deductions', '-${item['statutory_deductions']}'],
                ['LOP Deduction', '-${item['lop_deduction']}'],
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              color: PdfColors.green50,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Net Payable Salary', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                  pw.Text('INR ${item['net_pay']}', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
                ],
              ),
            ),
            pw.Spacer(),
            _footer(brand),
          ],
        ),
      ),
    );
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: '${_safeText('${item['employee_name'] ?? 'Employee'}_Payslip_${month}_$year').replaceAll(RegExp(r'\s+'), '_')}.pdf',
    );
  }

  static Future<void> printReportCard({
    required PdfBrandingHeader brand,
    required Map<String, dynamic> report,
  }) async {
    final exam = report['exam'] as Map<String, dynamic>;
    final student = report['student'] as Map<String, dynamic>;
    final subjects = (report['subjects'] as List).cast<Map<String, dynamic>>();
    final summary = report['summary'] as Map<String, dynamic>;

    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header(brand, 'ACADEMIC REPORT CARD'),
            _kvRow('Examination:', '${exam['name']}'),
            _kvRow('Student:', '${student['first_name']} ${student['last_name']} (${student['admission_no']})'),
            _kvRow('Program / Cohort:', '${student['program_name'] ?? '-'} | ${student['cohort_name'] ?? '-'}'),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headers: ['Code', 'Subject', 'Max', 'Pass', 'Obtained', 'Grade'],
              data: subjects
                  .map((s) => [
                        '${s['subject_code']}',
                        '${s['subject_name']}',
                        '${s['max_marks']}',
                        '${s['passing_marks']}',
                        s['is_absent'] == 1 ? 'AB' : '${s['marks_obtained']}',
                        '${s['grade']}',
                      ])
                  .toList(),
            ),
            pw.SizedBox(height: 16),
            _kvRow('Total Marks:', '${summary['totalObtained']} / ${summary['totalMax']} (${summary['percentage']}%)'),
            _kvRow('Final Result:', '${summary['result']}'),
            pw.Spacer(),
            _footer(brand),
          ],
        ),
      ),
    );
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: '${_safeText('${student['first_name']}_${student['last_name']}_${exam['name']}_Report_Card').replaceAll(RegExp(r'\s+'), '_')}.pdf',
    );
  }

  static Future<void> printCertificate({
    required PdfBrandingHeader brand,
    required Map<String, dynamic> cert,
  }) async {
    final typeLabel = '${cert['cert_type']}'.toUpperCase();
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _header(brand, '$typeLabel CERTIFICATE'),
            _kvRow('Certificate No:', '${cert['certificate_no']}'),
            _kvRow('Issue Date:', '${cert['issue_date']}'),
            pw.SizedBox(height: 24),
            pw.Text(
              'TO WHOMSOEVER IT MAY CONCERN',
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
            ),
            pw.SizedBox(height: 16),
            pw.Text(
              _safeText(
                'This is to certify that ${cert['student_name']} (ID: ${cert['admission_no']}) is/was a bonafide student of '
                '${brand.institutionName}, enrolled in ${cert['program_name'] ?? '-'} (${cert['cohort_name'] ?? '-'}).',
              ),
              style: const pw.TextStyle(fontSize: 12, lineSpacing: 5),
            ),
            if (cert['purpose'] != null && '${cert['purpose']}'.isNotEmpty) ...[
              pw.SizedBox(height: 12),
              pw.Text('Purpose: ${_safeText('${cert['purpose']}')}', style: const pw.TextStyle(fontSize: 11)),
            ],
            if (cert['remarks'] != null && '${cert['remarks']}'.isNotEmpty) ...[
              pw.SizedBox(height: 8),
              pw.Text('Remarks: ${_safeText('${cert['remarks']}')}', style: const pw.TextStyle(fontSize: 11)),
            ],
            pw.SizedBox(height: 60),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Issued By: ${_safeText('${cert['issued_by_name'] ?? 'Principal / Registrar'}')}', style: const pw.TextStyle(fontSize: 10)),
                pw.Text('Authorized Signatory', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.Spacer(),
            _footer(brand),
          ],
        ),
      ),
    );
    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: '${_safeText('${cert['student_name']}_${typeLabel}_Certificate').replaceAll(RegExp(r'\s+'), '_')}.pdf',
    );
  }

  static Future<void> generateAdmitCardPdf({
    required Map<String, dynamic> admitCard,
    required List<Map<String, dynamic>> timetable,
    required PdfBrandingHeader brand,
  }) async {
    final doc = pw.Document();
    final examTitle = _safeText('${admitCard['exam_name'] ?? 'Examination'}');
    final examTypeLabel = _safeText('${admitCard['exam_type'] ?? ''}').replaceAll('_', ' ').toUpperCase();
    final studentName = _safeText('${admitCard['student_name'] ?? 'Student'}');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a6,
        margin: const pw.EdgeInsets.all(10),
        build: (_) {
          pw.Widget compactKv(String k, String v) => pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 1.5),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('$k ', style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: PdfColors.grey700)),
                    pw.Expanded(child: pw.Text(_safeText(v), style: const pw.TextStyle(fontSize: 6.5))),
                  ],
                ),
              );

          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: pw.BoxDecoration(
                  color: PdfColors.green50,
                  border: pw.Border.all(color: PdfColors.green200),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            _safeText(brand.institutionName),
                            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.green900),
                          ),
                          if (brand.address != null && brand.address!.isNotEmpty)
                            pw.Text(_safeText(brand.address!), style: const pw.TextStyle(fontSize: 5.5, color: PdfColors.grey700)),
                        ],
                      ),
                    ),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                      decoration: pw.BoxDecoration(color: PdfColors.green900, borderRadius: pw.BorderRadius.circular(3)),
                      child: pw.Text('ADMIT CARD', style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Text(
                '$examTitle${examTypeLabel.isNotEmpty ? ' ($examTypeLabel)' : ''}',
                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.green900),
                textAlign: pw.TextAlign.center,
              ),
              pw.SizedBox(height: 5),
              pw.Container(
                padding: const pw.EdgeInsets.all(5),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          compactKv('Card No:', '${admitCard['admit_card_no'] ?? '-'}'),
                          compactKv('Student:', studentName),
                          compactKv('Adm / ID:', '${admitCard['admission_no'] ?? '-'}'),
                          compactKv('Roll No:', '${admitCard['roll_no'] ?? '-'}'),
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          compactKv('Class:', '${admitCard['program_name'] ?? '-'}'),
                          compactKv('Sec/Sem:', '${admitCard['cohort_name'] ?? '-'}'),
                          compactKv('Seat/Rm:', '${admitCard['seat_no'] ?? '-'} / ${admitCard['room_no'] ?? '-'}'),
                          if (admitCard['exam_center'] != null && '${admitCard['exam_center']}'.isNotEmpty)
                            compactKv('Center:', '${admitCard['exam_center']}'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Text('EXAM TIMETABLE', style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
              pw.SizedBox(height: 3),
              if (timetable.isEmpty)
                pw.Container(
                  padding: const pw.EdgeInsets.all(5),
                  decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300)),
                  child: pw.Text('No subject slots scheduled yet.', style: const pw.TextStyle(fontSize: 6.5)),
                )
              else
                pw.Table(
                  border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1.4),
                    1: const pw.FlexColumnWidth(1.6),
                    2: const pw.FlexColumnWidth(2.4),
                    3: const pw.FlexColumnWidth(0.9),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.green900),
                      children: ['Date', 'Time', 'Subject', 'Room']
                          .map(
                            (h) => pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
                              child: pw.Text(
                                h,
                                style: pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                    ...timetable.map((slot) {
                      pw.Widget cell(String txt) => pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                            child: pw.Text(_safeText(txt), style: const pw.TextStyle(fontSize: 6)),
                          );
                      return pw.TableRow(
                        children: [
                          cell('${slot['exam_date'] ?? '-'}'),
                          cell('${slot['start_time'] ?? '-'}-${slot['end_time'] ?? '-'}'),
                          cell('${slot['subject_name'] ?? '-'} (${slot['subject_code'] ?? ''})'),
                          cell('${slot['room_no'] ?? '-'}'),
                        ],
                      );
                    }),
                  ],
                ),
              if (admitCard['instructions'] != null && '${admitCard['instructions']}'.isNotEmpty) ...[
                pw.SizedBox(height: 5),
                pw.Text(
                  'Instructions: ${_safeText('${admitCard['instructions']}')}',
                  style: const pw.TextStyle(fontSize: 5.5, color: PdfColors.grey700),
                  maxLines: 3,
                ),
              ],
              pw.Spacer(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Container(width: 75, height: 0.7, color: PdfColors.grey500),
                      pw.SizedBox(height: 2),
                      pw.Text('Student Sign', style: const pw.TextStyle(fontSize: 6)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Container(width: 90, height: 0.7, color: PdfColors.grey500),
                      pw.SizedBox(height: 2),
                      pw.Text('Controller / Principal', style: pw.TextStyle(fontSize: 6, fontWeight: pw.FontWeight.bold)),
                    ],
                  ),
                ],
              ),
              if (brand.showVendorBranding) ...[
                pw.SizedBox(height: 4),
                pw.Text(
                  _safeText(brand.poweredByText),
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 5.5, color: PdfColors.grey600),
                ),
              ],
            ],
          );
        },
      ),
    );

    final fileBase = _safeText('${studentName}_${admitCard['admit_card_no'] ?? 'AdmitCard'}')
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    await Printing.sharePdf(bytes: await doc.save(), filename: '$fileBase.pdf');
  }
}
