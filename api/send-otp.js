const crypto = require('crypto');
const nodemailer = require('nodemailer');

function timingSafeSecretEqual(a, b) {
  const hashA = crypto.createHash('sha256').update(String(a || '')).digest();
  const hashB = crypto.createHash('sha256').update(String(b || '')).digest();
  return Boolean(a && b) && crypto.timingSafeEqual(hashA, hashB);
}

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, x-otp-secret');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  if (req.method !== 'POST') {
    return res.status(405).json({ success: false, error: 'Method not allowed' });
  }

  const expectedSecret = String(process.env.OTP_RELAY_SECRET || process.env.ADMIN_SECRET || '').trim();
  const gmailUser = String(process.env.GMAIL_USER || '').trim();
  const gmailPass = String(process.env.GMAIL_APP_PASS || '').trim();

  if (!expectedSecret || !gmailUser || !gmailPass) {
    return res.status(503).json({ success: false, error: 'OTP relay is not configured' });
  }

  const providedSecret = String(req.headers['x-otp-secret'] || '').trim();
  if (!timingSafeSecretEqual(providedSecret, expectedSecret)) {
    return res.status(401).json({ success: false, error: 'Unauthorized' });
  }

  try {
    const { email, otp } = req.body || {};
    const cleanEmail = String(email || '').trim().toLowerCase();
    const cleanOtp = String(otp || '').trim();

    if (!cleanEmail || !cleanOtp) {
      return res.status(400).json({ success: false, error: 'Email and OTP are required' });
    }
    if (!/^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/.test(cleanEmail)) {
      return res.status(400).json({ success: false, error: 'Invalid email format' });
    }
    if (!/^\d{6}$/.test(cleanOtp)) {
      return res.status(400).json({ success: false, error: 'Invalid OTP format' });
    }

    const transporter = nodemailer.createTransport({
      host: 'smtp.gmail.com',
      port: 465,
      secure: true,
      auth: {
        user: gmailUser,
        pass: gmailPass,
      },
    });

    const mailOptions = {
      from: `"GEC Patan Hostel" <${gmailUser}>`,
      to: cleanEmail,
      subject: `GEC Patan Hostel - Your OTP: ${cleanOtp}`,
      text: `Hello,\n\nYour verification OTP for GEC Patan Hostel Mess is: ${cleanOtp}\n\nThis code is valid for 10 minutes. Please do not share it with anyone.\n\nRegards,\nGEC Patan Hostel Mess`,
    };

    await transporter.sendMail(mailOptions);
    return res.status(200).json({ success: true, message: 'OTP sent successfully via Vercel SMTP' });
  } catch (error) {
    console.error('Vercel SMTP error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
};
