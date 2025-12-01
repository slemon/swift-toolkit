//
//  Copyright 2025 Readium Foundation. All rights reserved.
//  Use of this source code is governed by the BSD-style license
//  available in the top-level LICENSE file of the project.
//

// Translation module for EPUB content
// Handles paragraph extraction, translation injection, and visibility toggle

import { getCssSelector } from "css-selector-generator";
import { isScrollModeEnabled } from "./utils";

// CSS class names for translation elements
const CSS_CLASSES = {
  bilingualBlock: "readium-bilingual",
  original: "readium-original",
  translation: "readium-translation",
  hidden: "readium-translation-hidden",
};

// Attribute names
const ATTRS = {
  paragraphId: "data-readium-para-id",
  translated: "data-readium-translated",
};

// Inject translation styles into the document
function injectTranslationStyles() {
  const styleId = "readium-translation-styles";
  if (document.getElementById(styleId)) {
    return;
  }

  const style = document.createElement("style");
  style.id = styleId;
  style.textContent = `
    .${CSS_CLASSES.bilingualBlock} {
      margin-bottom: 1em;
    }
    .${CSS_CLASSES.original} {
      margin: 0;
    }
    .${CSS_CLASSES.translation} {
      color: #666;
      font-size: 0.95em;
      border-left: 3px solid #4a90d9;
      padding-left: 10px;
      margin: 6px 0 0 0;
      line-height: 1.6;
    }
    .${CSS_CLASSES.hidden} {
      display: none !important;
    }
    @media (prefers-color-scheme: dark) {
      .${CSS_CLASSES.translation} {
        color: #aaa;
        border-left-color: #5a9fd9;
      }
    }
  `;
  document.head.appendChild(style);
}

// Check if an element is a translatable paragraph
function isTranslatableParagraph(element) {
  if (!element || !element.tagName) return false;

  const tag = element.tagName.toLowerCase();
  const translatableTags = [
    "p",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "li",
    "blockquote",
    "figcaption",
  ];

  if (!translatableTags.includes(tag)) return false;

  // Skip empty or whitespace-only elements
  const text = element.textContent?.trim();
  if (!text || text.length < 2) return false;

  // Skip elements that are already part of a bilingual block
  if (element.closest(`.${CSS_CLASSES.bilingualBlock}`)) return false;

  // Skip elements that are already translated
  if (element.hasAttribute(ATTRS.translated)) return false;

  // Skip code elements
  if (element.closest("pre") || element.closest("code")) return false;

  return true;
}

// Generate a unique ID for a paragraph based on its CSS selector
function generateParagraphId(element) {
  try {
    return getCssSelector(element, {
      root: document.body,
    });
  } catch (e) {
    // Fallback: use a combination of tag and index
    const parent = element.parentElement;
    if (parent) {
      const siblings = Array.from(parent.children);
      const index = siblings.indexOf(element);
      return `${element.tagName.toLowerCase()}_${index}_${element.textContent?.substring(
        0,
        20
      )}`;
    }
    return `${element.tagName.toLowerCase()}_${Date.now()}`;
  }
}

// Get the progression (0-1) of an element within the document
function getElementProgression(element) {
  const rect = element.getBoundingClientRect();

  if (isScrollModeEnabled()) {
    // Scroll mode: vertical position
    const scrollTop = window.scrollY;
    const totalHeight = document.scrollingElement.scrollHeight;
    const elementTop = rect.top + scrollTop;
    return elementTop / totalHeight;
  } else {
    // Paginated mode: horizontal position
    const scrollLeft = Math.abs(window.scrollX);
    const totalWidth = document.scrollingElement.scrollWidth;
    const elementLeft = rect.left + scrollLeft;
    return elementLeft / totalWidth;
  }
}

// Check if an element is within a progression range
function isElementInProgressionRange(
  element,
  startProgression,
  endProgression
) {
  const progression = getElementProgression(element);
  return progression >= startProgression && progression <= endProgression;
}

// Check if an element is currently visible on screen
function isElementOnScreen(element) {
  const rect = element.getBoundingClientRect();

  if (isScrollModeEnabled()) {
    return rect.bottom > 0 && rect.top < window.innerHeight;
  } else {
    return rect.right > 0 && rect.left < window.innerWidth;
  }
}

// Extract all translatable paragraphs from the document
export function extractAllParagraphs() {
  const paragraphs = [];
  const elements = document.body.querySelectorAll(
    "p, h1, h2, h3, h4, h5, h6, li, blockquote, figcaption"
  );

  elements.forEach((element) => {
    if (isTranslatableParagraph(element)) {
      const id = generateParagraphId(element);
      paragraphs.push({
        id: id,
        text: element.textContent?.trim() || "",
        tag: element.tagName.toLowerCase(),
        progression: getElementProgression(element),
      });
    }
  });

  return paragraphs;
}

// Extract paragraphs within a specific progression range
export function extractParagraphsInRange(startProgression, endProgression) {
  const paragraphs = [];
  const elements = document.body.querySelectorAll(
    "p, h1, h2, h3, h4, h5, h6, li, blockquote, figcaption"
  );

  elements.forEach((element) => {
    if (
      isTranslatableParagraph(element) &&
      isElementInProgressionRange(element, startProgression, endProgression)
    ) {
      const id = generateParagraphId(element);
      paragraphs.push({
        id: id,
        text: element.textContent?.trim() || "",
        tag: element.tagName.toLowerCase(),
        progression: getElementProgression(element),
      });
    }
  });

  return paragraphs;
}

// Extract currently visible paragraphs on screen
export function extractVisibleParagraphs() {
  const paragraphs = [];
  const elements = document.body.querySelectorAll(
    "p, h1, h2, h3, h4, h5, h6, li, blockquote, figcaption"
  );

  elements.forEach((element) => {
    if (isTranslatableParagraph(element) && isElementOnScreen(element)) {
      const id = generateParagraphId(element);
      paragraphs.push({
        id: id,
        text: element.textContent?.trim() || "",
        tag: element.tagName.toLowerCase(),
        progression: getElementProgression(element),
      });
    }
  });

  return paragraphs;
}

// Find an element by its paragraph ID (CSS selector)
function findElementById(paragraphId) {
  try {
    return document.querySelector(paragraphId);
  } catch (e) {
    // Invalid selector, try alternative methods
    return null;
  }
}

// Inject a translation for a specific paragraph
export function injectTranslation(
  paragraphId,
  translatedText,
  targetLang = "zh"
) {
  injectTranslationStyles();

  const element = findElementById(paragraphId);
  if (!element) {
    return { success: false, error: "Element not found" };
  }

  // Check if already translated
  if (element.hasAttribute(ATTRS.translated)) {
    // Update existing translation
    const wrapper = element.closest(`.${CSS_CLASSES.bilingualBlock}`);
    if (wrapper) {
      const translationEl = wrapper.querySelector(
        `.${CSS_CLASSES.translation}`
      );
      if (translationEl) {
        translationEl.textContent = translatedText;
        return { success: true, updated: true };
      }
    }
  }

  // Create bilingual wrapper
  const wrapper = document.createElement("div");
  wrapper.className = CSS_CLASSES.bilingualBlock;
  wrapper.setAttribute(ATTRS.paragraphId, paragraphId);

  // Clone and wrap the original element
  const originalClone = element.cloneNode(true);
  originalClone.className =
    `${originalClone.className} ${CSS_CLASSES.original}`.trim();
  originalClone.setAttribute(ATTRS.translated, "true");

  // Create translation element
  const translationEl = document.createElement("p");
  translationEl.className = CSS_CLASSES.translation;
  translationEl.setAttribute("lang", targetLang);
  translationEl.textContent = translatedText;

  // Assemble the wrapper
  wrapper.appendChild(originalClone);
  wrapper.appendChild(translationEl);

  // Replace the original element with the wrapper
  element.parentNode.replaceChild(wrapper, element);

  return { success: true, updated: false };
}

// Inject multiple translations at once (batch operation)
export function injectTranslations(translations, targetLang = "zh") {
  injectTranslationStyles();

  const results = [];
  translations.forEach(({ paragraphId, translatedText }) => {
    const result = injectTranslation(paragraphId, translatedText, targetLang);
    results.push({
      paragraphId,
      ...result,
    });
  });

  return results;
}

// Toggle visibility of all translations
export function setTranslationVisibility(visible) {
  const translations = document.querySelectorAll(`.${CSS_CLASSES.translation}`);
  translations.forEach((el) => {
    if (visible) {
      el.classList.remove(CSS_CLASSES.hidden);
    } else {
      el.classList.add(CSS_CLASSES.hidden);
    }
  });

  return { success: true, count: translations.length };
}

// Remove all translations and restore original content
export function clearAllTranslations() {
  const wrappers = document.querySelectorAll(`.${CSS_CLASSES.bilingualBlock}`);

  wrappers.forEach((wrapper) => {
    const original = wrapper.querySelector(`.${CSS_CLASSES.original}`);
    if (original) {
      // Clone the original element and remove translation-related attributes/classes
      const restored = original.cloneNode(true);
      restored.classList.remove(CSS_CLASSES.original);
      restored.removeAttribute(ATTRS.translated);

      // Replace wrapper with restored original
      wrapper.parentNode.replaceChild(restored, wrapper);
    }
  });

  return { success: true, count: wrappers.length };
}

// Get statistics about translations in the current document
export function getTranslationStats() {
  const totalParagraphs = document.querySelectorAll(
    "p, h1, h2, h3, h4, h5, h6, li, blockquote, figcaption"
  ).length;
  const translatedCount = document.querySelectorAll(
    `.${CSS_CLASSES.bilingualBlock}`
  ).length;
  const visibleTranslations = document.querySelectorAll(
    `.${CSS_CLASSES.translation}:not(.${CSS_CLASSES.hidden})`
  ).length;

  return {
    total: totalParagraphs,
    translated: translatedCount,
    visible: visibleTranslations,
  };
}

// Get the current page size in terms of progression (how much progression one screen covers)
export function getPageProgressionSize() {
  if (isScrollModeEnabled()) {
    const viewportHeight = window.innerHeight;
    const totalHeight = document.scrollingElement.scrollHeight;
    return totalHeight > 0 ? viewportHeight / totalHeight : 0.1;
  } else {
    const viewportWidth = window.innerWidth;
    const totalWidth = document.scrollingElement.scrollWidth;
    return totalWidth > 0 ? viewportWidth / totalWidth : 0.1;
  }
}

// Get current progression range (start and end of visible area)
export function getCurrentProgressionRange() {
  if (isScrollModeEnabled()) {
    const scrollTop = window.scrollY;
    const viewportHeight = window.innerHeight;
    const totalHeight = document.scrollingElement.scrollHeight;

    if (totalHeight === 0) return { start: 0, end: 1 };

    return {
      start: scrollTop / totalHeight,
      end: (scrollTop + viewportHeight) / totalHeight,
    };
  } else {
    const scrollLeft = Math.abs(window.scrollX);
    const viewportWidth = window.innerWidth;
    const totalWidth = document.scrollingElement.scrollWidth;

    if (totalWidth === 0) return { start: 0, end: 1 };

    return {
      start: scrollLeft / totalWidth,
      end: (scrollLeft + viewportWidth) / totalWidth,
    };
  }
}
