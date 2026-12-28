import { productText } from "./product-name.mjs";

let messages = {};

export function setMessages(catalog) {
  messages = catalog;
}

export function formatMessage(message, ...values) {
  return values.length ? message.replace(/\{(\d+)\}/g, (match, index) =>
    Number(index) < values.length ? String(values[index]) : match,
  ) : message;
}

export function translate(source, ...values) {
  return formatMessage(productText(Object.hasOwn(messages, source) ? messages[source] : source), ...values);
}

export function hasTranslation(source) {
  return Object.hasOwn(messages, source);
}
