/* Replace these values with the web app's public Firebase config. */
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'replace-me',
  appId: 'replace-me',
  messagingSenderId: 'replace-me',
  projectId: 'replace-me',
});

firebase.messaging();
