package dev.khonager.core_app;

import java.io.*;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.zip.ZipFile;

/** Both input bytes and output names are constrained by the embedded catalog. */
public final class PreviewPack {
    private PreviewPack() {}

    public static String hex(byte[] bytes) {
        StringBuilder out = new StringBuilder();
        for (byte b : bytes) out.append(String.format("%02x", b & 255));
        return out.toString();
    }

    public static void copy(InputStream input, File target, long size, String digest)
            throws IOException, NoSuchAlgorithmException {
        try (InputStream in = input) {
            File tmp = File.createTempFile("stage-", ".part", target.getAbsoluteFile().getParentFile());
            try {
                MessageDigest hash = MessageDigest.getInstance("SHA-256");
                try (FileOutputStream out = new FileOutputStream(tmp)) {
                    byte[] buf = new byte[65536];
                    int n;
                    long remaining = size;
                    while ((n = in.read(buf)) != -1) {
                        remaining -= n;
                        if (remaining < 0) throw new IOException("Oversized file");
                        hash.update(buf, 0, n);
                        out.write(buf, 0, n);
                    }
                    if (remaining != 0 || !digest.equals(hex(hash.digest())))
                        throw new IOException("Wrong file");
                    out.getFD().sync();
                }
                if (!tmp.renameTo(target)) throw new IOException("Storage error");
            } finally {
                tmp.delete();
            }
        }
    }

    public static void extract(File pack, String name, File target, long size, String digest)
            throws IOException, NoSuchAlgorithmException {
        try (ZipFile zip = new ZipFile(pack)) {
            java.util.zip.ZipEntry entry = zip.getEntry(name);
            if (entry == null || entry.getSize() != size) throw new IOException("Missing app");
            copy(zip.getInputStream(entry), target, size, digest);
        }
    }
}
