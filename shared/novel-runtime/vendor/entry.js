// Entry of dist/vendor.js: the libraries LNReader plugins `require`.
import * as cheerio from "cheerio";
import * as htmlparser2 from "htmlparser2";
import dayjs from "dayjs";
import { gcm } from "@noble/ciphers/aes.js";

export const vendor = {
    cheerio: cheerio,
    htmlparser2: htmlparser2,
    dayjs: dayjs,
    "@libs/aes": { gcm: gcm },
};
